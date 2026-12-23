#import "InstallHooks.h"
#import "DNSConfiguration.h"
#import "DNSClient.h"
#import <objc/runtime.h>
#import <substrate.h>

static NSMutableDictionary<NSString *, NSValue *> *gOriginalImplementations;
static NSMapTable<id, NSDate *> *gRecentPreflights;
static NSLock *gHookLock;

static NSString *NFDHookKey(id object, SEL selector) {
    return [NSString stringWithFormat:@"%@::%@",
            NSStringFromClass(object_getClass(object)),
            NSStringFromSelector(selector)];
}

static IMP NFDOriginalFor(id object, SEL selector) {
    [gHookLock lock];
    NSValue *value = gOriginalImplementations[NFDHookKey(object, selector)];
    [gHookLock unlock];
    return value.pointerValue;
}

static BOOL NFDShouldSkipRecentPreflight(id object) {
    [gHookLock lock];
    NSDate *last = [gRecentPreflights objectForKey:object];
    BOOL recent = last && [[NSDate date] timeIntervalSinceDate:last] < 18.0;
    if (!recent) {
        [gRecentPreflights setObject:[NSDate date] forKey:object];
    }
    [gHookLock unlock];
    return recent;
}

static void NFDContinueOriginal(id object, SEL selector, IMP original) {
    if (!object || !original) return;
    ((void (*)(id, SEL))original)(object, selector);
}

static void NFDInstallActionReplacement(id self, SEL _cmd) {
    IMP original = NFDOriginalFor(self, _cmd);
    if (!original) return;

    DNSConfiguration *configuration = DNSConfiguration.shared;
    NSString *uid = configuration.uid;
    if (!configuration.enabled || uid.length == 0 || NFDShouldSkipRecentPreflight(self)) {
        NFDContinueOriginal(self, _cmd, original);
        return;
    }

    NSString *selectorName = NSStringFromSelector(_cmd);
    NSString *className = NSStringFromClass(object_getClass(self));
    NSLog(@"[NexRevokeDNS] Preflighting %@ on %@.", selectorName, className);

    id retainedObject = self;
    SEL retainedSelector = _cmd;
    [DNSClient allowPPQForUID:uid completion:^(BOOL success, NSString *message) {
        if (success) {
            NSLog(@"[NexRevokeDNS] %@", message);
        } else {
            NSLog(@"[NexRevokeDNS] PPQ preflight failed (%@). Continuing original operation.", message);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            NFDContinueOriginal(retainedObject, retainedSelector, original);
        });
    }];
}

static NSInteger NFDSelectorScore(NSString *name, BOOL selfUpdate) {
    NSString *lower = name.lowercaseString;
    if ([lower containsString:@":"] ||
        [lower containsString:@"cancel"] ||
        [lower containsString:@"stop"] ||
        [lower containsString:@"retry"] ||
        [lower containsString:@"check"] ||
        [lower containsString:@"refresh"] ||
        [lower containsString:@"complete"] ||
        [lower containsString:@"finish"] ||
        [lower containsString:@"dismiss"] ||
        [lower containsString:@"failure"] ||
        [lower hasPrefix:@"set"] ||
        [lower hasPrefix:@"is"] ||
        [lower hasPrefix:@"get"]) {
        return 0;
    }

    if (selfUpdate) {
        if ([lower isEqualToString:@"installupdate"] || [lower isEqualToString:@"performupdate"]) return 120;
        if ([lower containsString:@"install"] && [lower containsString:@"update"]) return 115;
        if ([lower isEqualToString:@"applyupdate"] || [lower isEqualToString:@"update"]) return 105;
        if ([lower containsString:@"update"]) return 90;
        if ([lower isEqualToString:@"start"] || [lower isEqualToString:@"run"]) return 55;
        return 0;
    }

    if ([lower isEqualToString:@"startinstall"] || [lower isEqualToString:@"performinstall"]) return 120;
    if ([lower containsString:@"install"]) return 110;
    if ([lower isEqualToString:@"start"] || [lower isEqualToString:@"run"]) return 100;
    if ([lower isEqualToString:@"execute"] || [lower isEqualToString:@"perform"]) return 85;
    if ([lower isEqualToString:@"begin"]) return 75;
    return 0;
}

static Class NFDFindFastSignClass(NSString *suffix, NSString *mangledName) {
    Class direct = NSClassFromString([@"FastSign." stringByAppendingString:suffix]);
    if (!direct) direct = objc_lookUpClass(mangledName.UTF8String);
    if (direct) return direct;

    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return Nil;

    Class *classes = (__unsafe_unretained Class *)calloc((size_t)count, sizeof(Class));
    if (!classes) return Nil;
    count = objc_getClassList(classes, count);

    Class match = Nil;
    for (int index = 0; index < count; index++) {
        const char *name = class_getName(classes[index]);
        if (name && [[NSString stringWithUTF8String:name] hasSuffix:suffix]) {
            match = classes[index];
            break;
        }
    }

    free(classes);
    return match;
}

static void NFDHookBestActionMethod(Class targetClass, BOOL selfUpdate) {
    if (!targetClass) {
        NSLog(@"[NexRevokeDNS] %@ runtime class was not found.",
              selfUpdate ? @"SelfUpdateModel" : @"InstallRun");
        return;
    }

    unsigned int methodCount = 0;
    Method *methods = class_copyMethodList(targetClass, &methodCount);
    Method bestMethod = NULL;
    NSInteger bestScore = 0;

    for (unsigned int index = 0; index < methodCount; index++) {
        Method method = methods[index];
        if (method_getNumberOfArguments(method) != 2) continue;

        char returnType[16] = {0};
        method_getReturnType(method, returnType, sizeof(returnType));
        if (returnType[0] != 'v') continue;

        SEL selector = method_getName(method);
        NSString *name = NSStringFromSelector(selector);
        NSInteger score = NFDSelectorScore(name, selfUpdate);
        if (score > 0) {
            NSLog(@"[NexRevokeDNS] Hook candidate %@ -[%@ %@] (score %ld).",
                  selfUpdate ? @"self-update" : @"install",
                  NSStringFromClass(targetClass), name, (long)score);
            if (score > bestScore) {
                bestScore = score;
                bestMethod = method;
            }
        }
    }

    if (bestMethod) {
        SEL selector = method_getName(bestMethod);
        IMP original = NULL;
        NSString *key = [NSString stringWithFormat:@"%@::%@",
                         NSStringFromClass(targetClass), NSStringFromSelector(selector)];

        MSHookMessageEx(targetClass, selector, (IMP)NFDInstallActionReplacement, &original);
        if (original) {
            [gHookLock lock];
            gOriginalImplementations[key] = [NSValue valueWithPointer:original];
            [gHookLock unlock];
            NSLog(@"[NexRevokeDNS] Hooked %@ -[%@ %@].",
                  selfUpdate ? @"self-update" : @"install",
                  NSStringFromClass(targetClass), NSStringFromSelector(selector));
        } else {
            NSLog(@"[NexRevokeDNS] Hook installation returned no original IMP for %@.", key);
        }
    } else {
        NSLog(@"[NexRevokeDNS] No compatible zero-argument action method found on %@.",
              NSStringFromClass(targetClass));
    }

    free(methods);
}

void NFDInstallHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gOriginalImplementations = [NSMutableDictionary dictionary];
        gRecentPreflights = [NSMapTable weakToStrongObjectsMapTable];
        gHookLock = [[NSLock alloc] init];

        Class installRun = NFDFindFastSignClass(@"InstallRun", @"_TtC8FastSign10InstallRun");
        Class selfUpdate = NFDFindFastSignClass(@"SelfUpdateModel", @"_TtC8FastSign15SelfUpdateModel");

        NFDHookBestActionMethod(installRun, NO);
        NFDHookBestActionMethod(selfUpdate, YES);
    });
}
