#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void NFDInstallHooks(void);
void NFDRunPPQPreflight(void);
extern void *gOriginalInstallRunPerform;
void NFDInstallRunPerformHook(void);

#ifdef __cplusplus
}
#endif
