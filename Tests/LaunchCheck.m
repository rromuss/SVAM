#import <Cocoa/Cocoa.h>
#import <mach/machine.h>

// Launch only our own new, hidden instance; never activate the app or the Finder.
int main(int argc, const char **argv) {
    if (argc != 3) return 2;
    @autoreleasepool {
        NSURL *bundle = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        cpu_type_t cpu = [@(argv[2]) isEqual:@"x86_64"] ? CPU_TYPE_X86_64 : CPU_TYPE_ARM64;
        NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
        config.activates = NO; config.hides = YES; config.createsNewApplicationInstance = YES;
        config.architecture = cpu;
        __block NSRunningApplication *instance = nil;
        __block NSError *failure = nil;
        [NSWorkspace.sharedWorkspace openApplicationAtURL:bundle configuration:config
                     completionHandler:^(NSRunningApplication *app, NSError *error) { instance = app; failure = error; }];
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:30];
        while (!failure && (!instance || !instance.finishedLaunching) && end.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        BOOL launched = instance && instance.finishedLaunching && !instance.terminated && instance.executableArchitecture == cpu;
        if (instance) {
            [instance terminate];
            NSDate *stop = [NSDate dateWithTimeIntervalSinceNow:10];
            while (!instance.terminated && stop.timeIntervalSinceNow > 0)
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        if (!launched || !instance.terminated) {
            fprintf(stderr,"Launch check failed: %s\n",failure.localizedDescription.UTF8String ?: argv[2]);
            return 1;
        }
        printf("Hidden launch passed: %s\n",argv[2]);
    }
    return 0;
}
