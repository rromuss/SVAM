#import "SVWindow.h"
#import "SVLanguage.h"
#import "SVMedia.h"

static NSTextField *Label(NSFont *font) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.font = font;
    field.lineBreakMode = NSLineBreakByTruncatingMiddle;
    return field;
}

@interface SVPickerRow : NSView
@property (nonatomic) NSTextField *caption;
@property (nonatomic) NSTextField *path;
@property (nonatomic) NSButton *button;
@end

@implementation SVPickerRow
- (instancetype)initWithRole:(SVPickerRole)role target:(id)target {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _caption = Label([NSFont systemFontOfSize:13 weight:NSFontWeightMedium]);
    _path = Label([NSFont systemFontOfSize:13]);
    [_path setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _button = [NSButton buttonWithTitle:@"" target:target action:@selector(choose:)];
    _button.tag = role;
    _button.identifier = @[@"video.choose", @"audio.choose", @"folder.choose"][role];
    NSBox *well = [NSBox new];
    well.boxType = NSBoxCustom;
    well.titlePosition = NSNoTitle;
    well.borderType = NSLineBorder;
    well.cornerRadius = 7;
    well.borderWidth = 1;
    well.borderColor = NSColor.separatorColor;
    well.fillColor = NSColor.controlBackgroundColor;
    well.contentViewMargins = NSZeroSize;
    for (NSView *v in @[_caption,well]) { v.translatesAutoresizingMaskIntoConstraints = NO; [self addSubview:v]; }
    for (NSView *v in @[_path,_button]) {
        v.translatesAutoresizingMaskIntoConstraints = NO; [well.contentView addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintEqualToConstant:42],
        [_caption.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_caption.widthAnchor constraintEqualToConstant:54],
        [_caption.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [well.leadingAnchor constraintEqualToAnchor:_caption.trailingAnchor constant:8],
        [well.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [well.topAnchor constraintEqualToAnchor:self.topAnchor],
        [well.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_path.leadingAnchor constraintEqualToAnchor:well.contentView.leadingAnchor constant:12],
        [_path.centerYAnchor constraintEqualToAnchor:well.contentView.centerYAnchor],
        [_path.trailingAnchor constraintLessThanOrEqualToAnchor:_button.leadingAnchor constant:-8],
        [_button.centerYAnchor constraintEqualToAnchor:well.contentView.centerYAnchor],
        [_button.trailingAnchor constraintEqualToAnchor:well.contentView.trailingAnchor constant:-8]
    ]];
    return self;
}
- (void)update:(NSString *)key url:(NSURL *)url enabled:(BOOL)enabled {
    _caption.stringValue = SVText(key);
    _button.title = SVText(@"choose");
    _button.accessibilityLabel = SVText([@"choose." stringByAppendingString:key]);
    _button.enabled = enabled;
    _path.stringValue = url.lastPathComponent ?: SVText([key isEqual:@"folder"] ? @"empty.folder" : @"empty.file");
    _path.textColor = url ? NSColor.labelColor : NSColor.secondaryLabelColor;
    _path.toolTip = url.path;
}
@end

@implementation SVWindow {
    NSSegmentedControl *_mode;
    NSPopUpButton *_language;
    NSArray<SVPickerRow *> *_rows;
    NSTextField *_count, *_status;
    NSProgressIndicator *_progress;
    NSScrollView *_reportBox;
    NSTextView *_report;
    NSButton *_join, *_reveal;
    NSURL *_videoURL, *_audioURL, *_folderURL, *_lastOutput;
    SVScan *_scan;
    BOOL _scanning, _finished;
    NSString *_workingLabel;
    NSUInteger _total, _succeeded;
    NSMutableArray<NSArray *> *_errors;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,570,261)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:window])) return nil;
    window.title = @"simple VA merge";
    window.contentMinSize = NSMakeSize(490,261);
    window.releasedWhenClosed = NO;
    window.delegate = self;
    [window center];
    _errors = [NSMutableArray array];
    [self buildControls];
    [self render];
    return self;
}

- (BOOL)batch { return _mode.selectedSegment == 1; }

- (void)buildControls {
    NSView *view = self.window.contentView;
    _mode = [NSSegmentedControl segmentedControlWithLabels:@[@" ",@" "] trackingMode:NSSegmentSwitchTrackingSelectOne
                                                    target:self action:@selector(changeMode:)];
    _mode.identifier = @"mode";
    _mode.selectedSegment = 0;
    [_mode setWidth:100 forSegment:0];
    [_mode setWidth:100 forSegment:1];
    _language = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_language addItemsWithTitles:@[@"English",@"Русский"]];
    _language.target = self; _language.action = @selector(changeLanguage:); _language.identifier = @"language";
    _rows = @[[[SVPickerRow alloc] initWithRole:SVVideo target:self],
              [[SVPickerRow alloc] initWithRole:SVAudio target:self],
              [[SVPickerRow alloc] initWithRole:SVFolder target:self]];
    NSStackView *pickers = [NSStackView stackViewWithViews:_rows];
    pickers.orientation = NSUserInterfaceLayoutOrientationVertical;
    pickers.alignment = NSLayoutAttributeLeading;
    pickers.spacing = 8;
    for (NSView *row in _rows) [row.widthAnchor constraintEqualToAnchor:pickers.widthAnchor].active = YES;
    _count = Label([NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]); _count.identifier = @"count";
    _reportBox = [NSScrollView new];
    _reportBox.hasVerticalScroller = YES; _reportBox.autohidesScrollers = YES; _reportBox.drawsBackground = NO;
    _report = [[NSTextView alloc] initWithFrame:NSMakeRect(0,0,440,80)];
    _report.editable = NO; _report.selectable = YES; _report.drawsBackground = NO;
    _report.font = [NSFont systemFontOfSize:12]; _report.textColor = NSColor.secondaryLabelColor;
    _report.textContainerInset = NSZeroSize; _report.textContainer.lineFragmentPadding = 0;
    _report.verticallyResizable = YES; _report.horizontallyResizable = NO;
    _report.autoresizingMask = NSViewWidthSizable; _report.textContainer.widthTracksTextView = YES;
    _reportBox.documentView = _report; _reportBox.identifier = @"report";

    _join = [NSButton buttonWithTitle:@"" target:self action:@selector(merge:)];
    _join.identifier = @"merge"; _join.bezelStyle = NSBezelStyleRounded; _join.keyEquivalent = @"\r";
    self.window.defaultButtonCell = (NSButtonCell *)_join.cell;
    _reveal = [NSButton buttonWithTitle:@"" target:self action:@selector(reveal:)];
    _reveal.bezelStyle = NSBezelStyleRounded; _reveal.controlSize = NSControlSizeSmall;
    _status = Label([NSFont systemFontOfSize:12]); _status.identifier = @"status";
    [_status setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _progress = [NSProgressIndicator new]; _progress.style = NSProgressIndicatorStyleSpinning;
    _progress.controlSize = NSControlSizeSmall; _progress.displayedWhenStopped = NO;
    NSStackView *feedback = [NSStackView stackViewWithViews:@[_progress,_status,_reveal]];
    feedback.spacing = 7; feedback.alignment = NSLayoutAttributeCenterY;
    NSBox *line = [NSBox new]; line.boxType = NSBoxSeparator;
    for (NSView *v in @[_mode,_language,pickers,_count,_reportBox,line,feedback,_join]) {
        v.translatesAutoresizingMaskIntoConstraints = NO; [view addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [_mode.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:24],
        [_mode.topAnchor constraintEqualToAnchor:view.topAnchor constant:21],
        [_language.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-24],
        [_language.centerYAnchor constraintEqualToAnchor:_mode.centerYAnchor],
        [pickers.leadingAnchor constraintEqualToAnchor:_mode.leadingAnchor],
        [pickers.trailingAnchor constraintEqualToAnchor:_language.trailingAnchor],
        [pickers.topAnchor constraintEqualToAnchor:_mode.bottomAnchor constant:22],
        [_count.leadingAnchor constraintEqualToAnchor:pickers.leadingAnchor],
        [_count.topAnchor constraintEqualToAnchor:pickers.bottomAnchor constant:13],
        [_reportBox.leadingAnchor constraintEqualToAnchor:pickers.leadingAnchor],
        [_reportBox.trailingAnchor constraintEqualToAnchor:pickers.trailingAnchor],
        [_reportBox.topAnchor constraintEqualToAnchor:_count.bottomAnchor constant:8],
        [_reportBox.bottomAnchor constraintEqualToAnchor:line.topAnchor constant:-10],
        [line.leadingAnchor constraintEqualToAnchor:pickers.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:pickers.trailingAnchor],
        [line.bottomAnchor constraintEqualToAnchor:_join.topAnchor constant:-12],
        [_join.trailingAnchor constraintEqualToAnchor:pickers.trailingAnchor],
        [_join.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-17],
        [_join.widthAnchor constraintGreaterThanOrEqualToConstant:106],
        [feedback.leadingAnchor constraintEqualToAnchor:pickers.leadingAnchor],
        [feedback.trailingAnchor constraintLessThanOrEqualToAnchor:_join.leadingAnchor constant:-10],
        [feedback.centerYAnchor constraintEqualToAnchor:_join.centerYAnchor]
    ]];
}

- (void)resetResults {
    _finished = NO; _total = 0; _succeeded = 0; _lastOutput = nil; _workingLabel = nil;
    [_errors removeAllObjects];
}
- (void)changeMode:(id)sender { [self resetResults]; [self render]; }
- (void)changeLanguage:(id)sender {
    SVSetLanguage(_language.indexOfSelectedItem == 1 ? @"ru" : @"en");
    [self render];
    [NSNotificationCenter.defaultCenter postNotificationName:@"SVLanguageDidChange" object:self];
}
- (void)choose:(NSButton *)sender {
    SVPickerRole role = sender.tag;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = role == SVFolder; panel.canChooseFiles = role != SVFolder;
    panel.allowsMultipleSelection = NO;
    if (role != SVFolder) panel.allowedFileTypes = @[@"mp4"];
    panel.title = SVText(@[@"choose.video",@"choose.audio",@"choose.folder"][role]);
    panel.prompt = SVText(@"choose.ok");
    NSURL *previous = role == SVFolder ? _folderURL : (_videoURL ?: _audioURL).URLByDeletingLastPathComponent;
    if (previous) panel.directoryURL = previous;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK && panel.URL) [self acceptURL:panel.URL forRole:role];
    }];
}
- (void)acceptURL:(NSURL *)url forRole:(SVPickerRole)role {
    if (_merging || _scanning) return;
    [self resetResults];
    if (role == SVVideo) _videoURL = url;
    else if (role == SVAudio) _audioURL = url;
    else {
        _folderURL = url; _scan = nil; _scanning = YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            SVScan *scan = [SVScan scanFolder:url];
            dispatch_async(dispatch_get_main_queue(), ^{ self->_scan = scan; self->_scanning = NO; [self render]; });
        });
    }
    [self render];
}
- (void)merge:(id)sender {
    if (_merging || _scanning || !_join.enabled) return;
    NSArray<SVPair *> *pairs = self.batch ? _scan.pairs : @[[SVPair simpleVideo:_videoURL audio:_audioURL]];
    if (!pairs.count) return;
    [self resetResults]; _total = pairs.count; _merging = YES;
    [self render];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        for (SVPair *pair in pairs) @autoreleasepool {
            if (self.quitAfterCurrentFile) break;
            dispatch_async(dispatch_get_main_queue(), ^{ self->_workingLabel = pair.label; [self renderStatus]; });
            NSError *error = nil;
            NSURL *out = SVMerge(pair,&error);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (out) { self->_succeeded++; self->_lastOutput = out; }
                else [self->_errors addObject:@[pair.label,error]];
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_merging = NO; self->_finished = YES; self->_workingLabel = nil;
            [self render];
            if (self.quitAfterCurrentFile) [NSApp replyToApplicationShouldTerminate:YES];
        });
    });
}
- (void)reveal:(id)sender {
    if (_lastOutput) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[_lastOutput]];
}
- (void)renderStatus {
    NSString *text = @"";
    if (_scanning) text = SVText(@"scanning");
    else if (_merging && _workingLabel) text = [NSString stringWithFormat:SVText(@"merging"),_workingLabel];
    else if (_finished && self.batch) text = [NSString stringWithFormat:SVText(@"done.batch"),_succeeded,_total];
    else if (_finished && _lastOutput) text = [NSString stringWithFormat:SVText(@"done.simple"),_lastOutput.lastPathComponent];
    else if (_errors.count) text = SVText(@"failed");
    _status.stringValue = text; _status.toolTip = text; _status.hidden = !text.length;
    _reveal.hidden = !_finished || !_lastOutput || self.batch;
    _progress.hidden = !_scanning && !_merging;
    if (_progress.hidden) [_progress stopAnimation:nil]; else [_progress startAnimation:nil];
}
- (void)render {
    BOOL batch = self.batch, idle = !_scanning && !_merging;
    _mode.accessibilityLabel = SVText(@"mode");
    [_mode setLabel:SVText(@"mode.simple") forSegment:0]; [_mode setLabel:SVText(@"mode.batch") forSegment:1];
    _mode.enabled = idle; _language.enabled = !_merging; _language.accessibilityLabel = SVText(@"language");
    [_language selectItemAtIndex:[SVLanguage() isEqual:@"ru"] ? 1 : 0];
    [_rows[SVVideo] update:@"video" url:_videoURL enabled:idle]; _rows[SVVideo].hidden = batch;
    [_rows[SVAudio] update:@"audio" url:_audioURL enabled:idle]; _rows[SVAudio].hidden = batch;
    [_rows[SVFolder] update:@"folder" url:_folderURL enabled:idle]; _rows[SVFolder].hidden = !batch;
    NSUInteger n = _scan.pairs.count;
    BOOL russian = [SVLanguage() isEqual:@"ru"];
    NSString *countKey = @"count.many";
    if (russian ? (n % 10 == 1 && n % 100 != 11) : n == 1) countKey = @"count.one";
    else if (russian && n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) countKey = @"count.few";
    _count.hidden = !batch || !_scan;
    _count.stringValue = [NSString stringWithFormat:SVText(countKey),n];
    _join.title = SVText(@"merge"); _join.enabled = idle && (batch ? n > 0 : _videoURL && _audioURL);
    _join.bezelColor = _join.enabled ? NSColor.controlAccentColor : nil;
    _reveal.title = SVText(@"reveal");
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (batch) for (SVNotice *notice in _scan.notices)
        [lines addObject:[NSString stringWithFormat:SVText(@"notice"),notice.label,SVText(notice.messageKey)]];
    for (NSArray *item in _errors) {
        NSError *error = item[1];
        NSString *reason = error.userInfo[@"SVMessageKey"] ? SVText(error.userInfo[@"SVMessageKey"]) : error.localizedDescription;
        [lines addObject:[NSString stringWithFormat:SVText(@"failed.item"),item[0],reason]];
    }
    _report.string = [lines componentsJoinedByString:@"\n\n"]; _report.accessibilityLabel = SVText(@"report");
    _reportBox.hidden = !lines.count;
    CGFloat reportHeight = batch ? 261 : 301;
    if (lines.count > 1) reportHeight += 32 * MIN(lines.count - 1, (NSUInteger)4);
    if (lines.count && self.window.contentView.bounds.size.height < reportHeight) {
        NSRect frame = self.window.frame;
        CGFloat change = reportHeight - self.window.contentView.bounds.size.height;
        frame.origin.y -= change; frame.size.height += change;
        [self.window setFrame:frame display:YES animate:self.window.isVisible &&
             !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion];
    }
    [self renderStatus];
}
@end
