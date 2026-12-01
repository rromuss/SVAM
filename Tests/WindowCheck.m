#import <Cocoa/Cocoa.h>
#import "../Sources/SVWindow.h"
#import "../Sources/SVLanguage.h"

static NSView *Find(NSView *root, NSString *identifier) {
    if ([root.identifier isEqual:identifier]) return root;
    for (NSView *child in root.subviews) {
        NSView *found = Find(child,identifier);
        if (found) return found;
    }
    return nil;
}

static void Check(BOOL condition, const char *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n",message); exit(1); }
}

static void WaitFor(BOOL (^ready)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:45];
    while (!ready() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.025]];
    Check(ready(), "UI timed out");
}

static void Select(NSControl *control) {
    [control sendAction:control.action to:control.target];
}

static void Snapshot(NSWindow *window, NSString *path) {
    if (!path) return;
    // Capture our own window only. Keep it offscreen and below normal windows.
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    window.level = NSNormalWindowLevel - 1;
    [window setFrameOrigin:NSMakePoint(-10000, -10000)];
    [window orderBack:nil];
    [window.contentView layoutSubtreeIfNeeded];
    [window displayIfNeeded];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.4]];
    NSTask *capture = [NSTask new];
    capture.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    capture.arguments = @[@"-x", @"-o", @"-l", [@(window.windowNumber) stringValue], path];
    NSError *error = nil;
    Check([capture launchAndReturnError:&error], "window-only capture");
    [capture waitUntilExit];
    [window orderOut:nil];
    Check(capture.terminationStatus == 0, "window-only preview write");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyProhibited];
        if (argc == 3 && [@(argv[1]) isEqual:@"--expect-language"]) {
            Check([[NSUserDefaults.standardUserDefaults stringForKey:@"SVAMLanguage"] isEqual:@(argv[2])] &&
                  [SVLanguage() isEqual:@(argv[2])], "language after relaunch");
            puts("AppKit: language preference survived a relaunch."); return 0;
        }
        if (argc < 4) return 2;
        SVSetLanguage(@"en");
        SVWindow *controller = [SVWindow new]; // Never show or activate this window.
        NSView *view = controller.window.contentView;
        NSPopUpButton *language = (id)Find(view,@"language");
        NSSegmentedControl *mode = (id)Find(view,@"mode");
        NSButton *join = (id)Find(view,@"merge");
        NSTextField *count = (id)Find(view,@"count"), *status = (id)Find(view,@"status");
        Check(language && mode && join && count && status, "controls");
        Check([join.title isEqual:@"Merge"] && !join.enabled && count.hidden, "simple English");
        [controller acceptURL:[NSURL fileURLWithPath:@(argv[1])] forRole:SVVideo];
        [controller acceptURL:[NSURL fileURLWithPath:@(argv[2])] forRole:SVAudio];
        Check(join.enabled && count.hidden, "manual selection");
        if (argc >= 5) Snapshot(controller.window,[@(argv[4]) stringByAppendingPathComponent:@"simple-en.png"]);
        [join performClick:nil];
        WaitFor(^BOOL{ return !controller.merging && [status.stringValue hasPrefix:@"Saved "]; });
        [language selectItemAtIndex:1]; Select(language);
        Check([SVLanguage() isEqual:@"ru"] && [join.title isEqual:@"Объединить"], "Russian switch");
        Check([[[NSUserDefaults standardUserDefaults] stringForKey:@"SVAMLanguage"] isEqual:@"ru"], "saved preference");
        if (argc >= 5) Snapshot(controller.window,[@(argv[4]) stringByAppendingPathComponent:@"simple-ru.png"]);
        mode.selectedSegment = 1; Select(mode);
        [controller acceptURL:[NSURL fileURLWithPath:@(argv[3])] forRole:SVFolder];
        WaitFor(^BOOL{ return join.enabled && !count.hidden; });
        Check([count.stringValue hasPrefix:@"К созданию"], "batch Russian count");
        if (argc >= 5) Snapshot(controller.window,[@(argv[4]) stringByAppendingPathComponent:@"batch-ru.png"]);
        NSScrollView *report = (id)Find(view,@"report");
        Check([[(NSTextView *)report.documentView string] containsString:@"уже объединены видео и звук"], "Russian warning");
        [language selectItemAtIndex:0]; Select(language);
        Check([count.stringValue containsString:@"output file"] &&
              [[(NSTextView *)report.documentView string] containsString:@"already contain video and audio"], "live batch translation");
        if (argc >= 5) Snapshot(controller.window,[@(argv[4]) stringByAppendingPathComponent:@"batch-en.png"]);
        [join performClick:nil];
        WaitFor(^BOOL{ return !controller.merging && [status.stringValue hasPrefix:@"Created "]; });
        mode.selectedSegment = 0; Select(mode);
        Check(count.hidden, "count hidden on return to simple");
        [language selectItemAtIndex:1]; Select(language);
        puts("AppKit: English/Russian, both merge actions, preflight count, exclusions and saved language passed.");
    }
    return 0;
}
