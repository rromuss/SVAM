#import <Cocoa/Cocoa.h>
#import "SVWindow.h"
#import "SVLanguage.h"

@interface SVAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic) SVWindow *controller;
@end

@implementation SVAppDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self updateMenu];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageChanged:)
                                               name:@"SVLanguageDidChange" object:nil];
    self.controller = [SVWindow new];
    if (NSApp.isActive) [self.controller showWindow:nil];
    else [self.controller.window orderBack:nil];
}
- (void)languageChanged:(NSNotification *)notification { [self updateMenu]; }
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    if (self.controller && !self.controller.window.isMiniaturized) [self.controller showWindow:nil];
}
- (void)updateMenu {
    NSMenu *bar = [NSMenu new];
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"simple VA merge"];
    [app addItemWithTitle:SVText(@"menu.about") action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app addItem:NSMenuItem.separatorItem];
    [app addItemWithTitle:SVText(@"menu.quit") action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenuItem *appItem = [bar addItemWithTitle:app.title action:nil keyEquivalent:@""];
    appItem.submenu = app;
    NSMenu *file = [[NSMenu alloc] initWithTitle:SVText(@"menu.file")];
    [file addItemWithTitle:SVText(@"menu.close") action:@selector(performClose:) keyEquivalent:@"w"];
    NSMenuItem *fileItem = [bar addItemWithTitle:file.title action:nil keyEquivalent:@""];
    fileItem.submenu = file;
    NSApp.mainMenu = bar;
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    if (!visible) [self.controller showWindow:nil];
    return YES;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (!self.controller.merging) return NSTerminateNow;
    self.controller.quitAfterCurrentFile = YES;
    return NSTerminateLater;
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        [application setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) SVAppDelegate *delegate = [SVAppDelegate new];
        application.delegate = delegate;
        [application run];
    }
    return 0;
}
