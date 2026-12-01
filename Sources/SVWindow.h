#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, SVPickerRole) { SVVideo, SVAudio, SVFolder };

@interface SVWindow : NSWindowController <NSWindowDelegate>
@property (nonatomic, readonly) BOOL merging;
@property (atomic) BOOL quitAfterCurrentFile;
- (void)acceptURL:(NSURL *)url forRole:(SVPickerRole)role;
@end
