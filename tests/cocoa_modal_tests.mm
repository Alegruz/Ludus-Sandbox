#include "ui/cocoa_modal_hud.h"

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

@interface SandboxTestCanvas : NSView
@end
@implementation SandboxTestCanvas
- (BOOL)acceptsFirstResponder
{
    return YES;
}
@end

namespace
{
void SendKey(NSWindow* window, unsigned short key, NSEventType type, NSString* text) noexcept
{
    NSEvent* event = [NSEvent keyEventWithType:type
                                      location:NSZeroPoint
                                 modifierFlags:0
                                     timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:window.windowNumber
                                       context:nil
                                    characters:text
                   charactersIgnoringModifiers:text
                                     isARepeat:NO
                                       keyCode:key];
    [NSApp sendEvent:event];
}

void PressKey(NSWindow* window, unsigned short key, NSString* text) noexcept
{
    SendKey(window, key, NSEventTypeKeyDown, text);
    SendKey(window, key, NSEventTypeKeyUp, text);
}

id FindSemantic(NSView* view, NSString* name) noexcept
{
    for (NSView* child in view.subviews)
    {
        for (id element in child.accessibilityChildren)
        {
            if ([[element accessibilityLabel] isEqualToString:name] == YES)
            {
                return element;
            }
        }
    }
    return nil;
}
} // namespace

int main()
{
    @autoreleasepool
    {
        (void)NSApplication.sharedApplication;
        NSWindow* window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 450, 280)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        SandboxTestCanvas* view = [[SandboxTestCanvas alloc] initWithFrame:window.contentView.bounds];
        window.contentView = view;
        [window makeKeyAndOrderFront:nil];
        (void)[window makeFirstResponder:view];
        ludus::sandbox::CocoaModalHud fixture;
        fixture.Attach((__bridge void*)view);
        if (FindSemantic(view, @"Open crew message") == nil)
        {
            return 1;
        }
        PressKey(window, kVK_Return, @"\r");
        if (FindSemantic(view, @"Crew message") == nil || [window.firstResponder isKindOfClass:NSTextView.class] == NO)
        {
            return 2;
        }
        NSTextView* field = (NSTextView*)window.firstResponder;
        const NSUInteger textLength = field.string.length;
        PressKey(window, kVK_ANSI_X, @"x");
        if (field.string.length != textLength + 1)
        {
            return 3;
        }
        NSString* edited = [field.string copy];
        [field setMarkedText:@"\u6D77" selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
        if (field.hasMarkedText == NO)
        {
            return 4;
        }
        SendKey(window, kVK_Return, NSEventTypeKeyDown, @"\r");
        if (field.hasMarkedText == YES)
        {
            [field insertText:@"\u6D77" replacementRange:NSMakeRange(NSNotFound, 0)];
        }
        SendKey(window, kVK_Return, NSEventTypeKeyUp, @"\r");
        if (FindSemantic(view, @"Crew message") == nil || field.hasMarkedText == YES ||
            [field.string isEqualToString:[edited stringByAppendingString:@"\u6D77"]] == NO)
        {
            NSLog(@"Expected marked candidate once. Base [%@], observed [%@], marked %d.",
                  edited,
                  field.string,
                  field.hasMarkedText);
            return 5;
        }
        PressKey(window, kVK_Return, @"\r");
        if (FindSemantic(view, @"Open crew message") == nil || FindSemantic(view, @"Crew message") != nil)
        {
            return 6;
        }
        PressKey(window, kVK_Return, @"\r");
        PressKey(window, kVK_Tab, @"\t");
        PressKey(window, kVK_Return, @"\r");
        id status = FindSemantic(view, @"Message status");
        if ([[status accessibilityValue] isEqualToString:@"Draft discarded. You can open a new draft."] == NO)
        {
            return 7;
        }
        fixture.Detach();
        [window orderOut:nil];
    }
    return 0;
}
