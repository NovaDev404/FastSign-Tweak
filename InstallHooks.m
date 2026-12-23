#import "InstallHooks.h"
#import "DNSConfiguration.h"
#import "DNSClient.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <substrate.h>
#import <stdint.h>
#import <string.h>

void *gOriginalInstallRunPerform = NULL;

static const char *kInstallRunPerformSymbol =
    "_$s8FastSign10InstallRunC7perform6source5title7options4cert5paths8password10selfUpdateyAA9AppSourceO_SSAA0B7OptionsVAA11CertificateVAA0Q5StoreV5PathsVSSAA04SelfM0O6TargetVSgtYaF";

static uintptr_t NFDAddressOfLocalSymbol(const struct mach_header_64 *header,
                                         intptr_t slide,
                                         const char *wantedName) {
    if (!header || header->magic != MH_MAGIC_64 || !wantedName) return 0;

    const struct symtab_command *symtab = NULL;
    const struct segment_command_64 *linkedit = NULL;

    const uint8_t *cursor = (const uint8_t *)header + sizeof(struct mach_header_64);
    for (uint32_t index = 0; index < header->ncmds; index++) {
        const struct load_command *command = (const struct load_command *)cursor;
        if (command->cmd == LC_SYMTAB) {
            symtab = (const struct symtab_command *)command;
        } else if (command->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *segment =
                (const struct segment_command_64 *)command;
            if (strncmp(segment->segname, SEG_LINKEDIT, sizeof(segment->segname)) == 0) {
                linkedit = segment;
            }
        }
        cursor += command->cmdsize;
    }

    if (!symtab || !linkedit || symtab->nsyms == 0 || symtab->strsize == 0) return 0;

    uintptr_t linkeditBase = (uintptr_t)((intptr_t)linkedit->vmaddr +
                                          slide -
                                          (intptr_t)linkedit->fileoff);
    const struct nlist_64 *symbols =
        (const struct nlist_64 *)(linkeditBase + symtab->symoff - linkedit->fileoff);
    const char *strings =
        (const char *)(linkeditBase + symtab->stroff - linkedit->fileoff);

    for (uint32_t index = 0; index < symtab->nsyms; index++) {
        const struct nlist_64 *symbol = &symbols[index];
        if ((symbol->n_type & N_STAB) != 0 || (symbol->n_type & N_TYPE) != N_SECT) continue;
        if (symbol->n_un.n_strx == 0 || symbol->n_un.n_strx >= symtab->strsize) continue;

        const char *name = strings + symbol->n_un.n_strx;
        if (strcmp(name, wantedName) == 0 && symbol->n_value != 0) {
            return (uintptr_t)symbol->n_value + (uintptr_t)slide;
        }
    }

    return 0;
}

void NFDRunPPQPreflight(void) {
    @autoreleasepool {
        DNSConfiguration *configuration = DNSConfiguration.shared;
        if (!configuration.enabled) {
            NSLog(@"[NexRevokeDNS] Dynamic is disabled; install continues without PPQ preflight.");
            return;
        }

        NSString *uid = configuration.uid;
        if (uid.length == 0) {
            NSLog(@"[NexRevokeDNS] Dynamic is enabled but no UID is configured; install continues.");
            return;
        }

        NSLog(@"[NexRevokeDNS] Requesting PPQ allowance before FastSign install/update.");
        dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
        __block BOOL succeeded = NO;
        __block NSString *responseMessage = @"No response received.";

        [DNSClient allowPPQForUID:uid completion:^(BOOL success, NSString *message) {
            succeeded = success;
            responseMessage = message ?: @"Empty response.";
            dispatch_semaphore_signal(semaphore);
        }];

        dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC);
        if (dispatch_semaphore_wait(semaphore, deadline) != 0) {
            NSLog(@"[NexRevokeDNS] PPQ request timed out; continuing original operation.");
            return;
        }

        if (succeeded) {
            NSLog(@"[NexRevokeDNS] %@", responseMessage);
        } else {
            NSLog(@"[NexRevokeDNS] PPQ request failed (%@); continuing original operation.",
                  responseMessage);
        }
    }
}

void NFDInstallHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        uint32_t imageCount = _dyld_image_count();
        const struct mach_header_64 *mainHeader =
            (const struct mach_header_64 *)_dyld_get_image_header(0);
        intptr_t slide = _dyld_get_image_vmaddr_slide(0);

        if (!mainHeader || imageCount == 0) {
            NSLog(@"[NexRevokeDNS] Could not inspect the main executable.");
            return;
        }

        uintptr_t target = NFDAddressOfLocalSymbol(mainHeader, slide,
                                                    kInstallRunPerformSymbol);
        if (!target) {
            NSLog(@"[NexRevokeDNS] FastSign InstallRun.perform symbol was not found. "
                  "This FastSign build may have changed or stripped local symbols.");
            return;
        }

        MSHookFunction((void *)target, (void *)&NFDInstallRunPerformHook,
                       &gOriginalInstallRunPerform);
        if (!gOriginalInstallRunPerform) {
            NSLog(@"[NexRevokeDNS] Failed to install InstallRun.perform hook.");
            return;
        }

        NSLog(@"[NexRevokeDNS] Hooked FastSign InstallRun.perform at %p. "
              "This shared path covers app installs and FastSign self-updates.", (void *)target);
    });
}
