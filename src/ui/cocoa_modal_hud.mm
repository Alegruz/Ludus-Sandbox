#include "ui/cocoa_modal_hud.h"

#include <ludus/ui/cocoa_accessibility.h>

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <GameController/GameController.h>

using namespace ludus::ui;
using ludus::foundation::BorrowedView;
using ludus::sandbox::ModalHud;

namespace
{
constexpr float32 PAGE_SCROLL_POINTS = 128;

NSString* MakeString(BorrowedView<const char> text) noexcept
{
    return text.IsEmpty() ? @""
                          : [[NSString alloc] initWithBytes:text.GetDataOrNull()
                                                     length:text.GetSize()
                                                   encoding:NSUTF8StringEncoding];
}

BorrowedView<const char> GetBytes(NSData* bytes) noexcept
{
    return {static_cast<const char*>(bytes.bytes), bytes.length};
}

NSString* GetPlainText(id text) noexcept
{
    if ([text isKindOfClass:NSAttributedString.class])
    {
        return [text string];
    }
    return [text isKindOfClass:NSString.class] ? text : @"";
}

TextSelection GetSelection(NSString* value, NSRange selection) noexcept
{
    if (selection.location == NSNotFound || NSMaxRange(selection) > value.length)
    {
        return {};
    }
    return {
        [[value substringToIndex:selection.location] lengthOfBytesUsingEncoding:NSUTF8StringEncoding],
        [[value substringToIndex:NSMaxRange(selection)] lengthOfBytesUsingEncoding:NSUTF8StringEncoding],
    };
}
} // namespace

@interface LudusSandboxMessageView : NSTextView
@property(nonatomic) ModalHud* hud;
@property(nonatomic) BOOL isHandlingIme;
- (void)syncCommitted;
@end

@implementation LudusSandboxMessageView
- (void)syncCommitted
{
    NSString* value = self.string;
    NSData* bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
    TextEdit& edit = self.hud->GetDraft();
    if (edit.TrySetText(GetBytes(bytes)) == Status::Ok)
    {
        (void)edit.TrySelect(GetSelection(value, self.selectedRange));
        self.hud->Publish();
    }
}

- (BOOL)shouldChangeTextInRange:(NSRange)affected replacementString:(NSString*)replacement
{
    if (replacement != nil && affected.location != NSNotFound && NSMaxRange(affected) <= self.string.length)
    {
        NSString* next = [self.string stringByReplacingCharactersInRange:affected withString:replacement];
        if ([next lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > TextEdit::MAXIMUM_BYTES)
        {
            NSBeep();
            return NO;
        }
    }
    return [super shouldChangeTextInRange:affected replacementString:replacement];
}

- (void)setMarkedText:(id)text selectedRange:(NSRange)selection replacementRange:(NSRange)replacement
{
    TextEdit& edit = self.hud->GetDraft();
    if (edit.GetComposition().IsActive == false)
    {
        (void)edit.TrySelect(
            GetSelection(self.string, replacement.location == NSNotFound ? self.selectedRange : replacement));
    }
    NSString* value = GetPlainText(text);
    NSData* bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
    if (edit.TrySetComposition(GetBytes(bytes), GetSelection(value, selection)) != Status::Ok)
    {
        NSBeep();
        return;
    }
    self.isHandlingIme = YES;
    [super setMarkedText:text selectedRange:selection replacementRange:replacement];
    self.isHandlingIme = NO;
}

- (void)insertText:(id)text replacementRange:(NSRange)replacement
{
    TextEdit& edit = self.hud->GetDraft();
    if (self.hasMarkedText == NO && edit.GetComposition().IsActive == false)
    {
        [super insertText:text replacementRange:replacement];
        return;
    }
    self.isHandlingIme = YES;
    [super insertText:text replacementRange:replacement];
    self.isHandlingIme = NO;
    if (self.hasMarkedText == NO)
    {
        NSData* bytes = [GetPlainText(text) dataUsingEncoding:NSUTF8StringEncoding];
        (void)edit.TryCommitComposition(GetBytes(bytes));
        [self syncCommitted];
    }
}

- (void)unmarkText
{
    [super unmarkText];
    if (self.isHandlingIme == NO)
    {
        [self syncCommitted];
    }
}

- (void)insertNewline:(id)sender
{
    // The modal routes ordinary Return explicitly. An input method can consume
    // Return and send its candidate through insertText. Keep the single-line
    // field intact if AppKit instead dispatches its fallback newline command.
    (void)sender;
}

- (void)didChangeText
{
    [super didChangeText];
    if (self.isHandlingIme == NO && self.hasMarkedText == NO)
    {
        [self syncCommitted];
    }
}
@end

@interface LudusSandboxModalView : NSView
@property(nonatomic) ModalHud* hud;
@end

@implementation LudusSandboxModalView
- (BOOL)isFlipped
{
    return YES;
}
- (BOOL)isAccessibilityElement
{
    return NO;
}
- (NSView*)hitTest:(NSPoint)point
{
    (void)point;
    return nil;
}

- (void)drawRect:(NSRect)dirty
{
    (void)dirty;
    if (self.hud == nullptr)
    {
        return;
    }
    const ludus::ui::Context& context = self.hud->GetContext();
    for (const SemanticNode& node : context.GetSemanticNodes())
    {
        const ludus::ui::Rect bounds = node.Bounds;
        const NSRect rect = NSMakeRect(bounds.X, bounds.Y, bounds.Width, bounds.Height);
        if (NSIsEmptyRect(rect))
        {
            continue;
        }
        const bool isFocused = node.Id == context.GetFocused();
        if (node.SemanticRole == Role::Dialog || node.SemanticRole == Role::Button || node.SemanticRole == Role::Status)
        {
            NSColor* color = [NSColor colorWithSRGBRed:0.07 green:0.10 blue:0.15 alpha:1];
            if (node.SemanticRole == Role::Button)
            {
                color = isFocused ? [NSColor colorWithSRGBRed:0.12 green:0.37 blue:0.75 alpha:1]
                                  : [NSColor colorWithSRGBRed:0.16 green:0.23 blue:0.32 alpha:1];
            }
            [color setFill];
            NSRectFill(rect);
        }
        if (node.SemanticRole == Role::TextField)
        {
            continue;
        }
        NSString* text = MakeString(node.SemanticRole == Role::Status ? node.Value : node.Name);
        const CGFloat pointSize = node.SemanticRole == Role::Dialog ? 18 : 13;
        NSDictionary* attributes = @{
            NSForegroundColorAttributeName : node.IsEnabled ? NSColor.whiteColor : NSColor.lightGrayColor,
            NSFontAttributeName : [NSFont
                systemFontOfSize:pointSize
                          weight:node.SemanticRole == Role::Dialog ? NSFontWeightSemibold : NSFontWeightRegular],
        };
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(rect);
        [text drawWithRect:NSInsetRect(rect, 8, 4) options:NSStringDrawingUsesLineFragmentOrigin attributes:attributes];
        [NSGraphicsContext restoreGraphicsState];
    }
}
@end

@interface LudusSandboxModalSession : NSObject {
@public
    ModalHud Hud;
    CocoaAccessibility Accessibility;
    LudusSandboxModalView* Paint;
    LudusSandboxMessageView* Field;
    id KeyMonitor;
    id ResignObserver;
    __weak NSView* Parent;
    GCController* Controller;
    ludus::foundation::uint32 ControllerButtons;
    ludus::foundation::uint32 PressedKeyboard[128];
    CFTimeInterval CompletionTime;
    ludus::foundation::uint64 PublishedRevision;
    WidgetId PublishedFocus;
    BOOL HasFieldPointer;
}
- (void)sync;
- (InputResult)route:(Event)event;
- (BOOL)dispatchKey:(NSEvent*)event;
- (void)pollController;
@end

@implementation LudusSandboxModalSession
- (void)sync
{
    const WidgetId focus = Hud.GetContext().GetFocused();
    if (PublishedRevision != Hud.GetRevision() || PublishedFocus != focus)
    {
        Accessibility.Publish(Hud.GetContext());
        [Paint setNeedsDisplay:YES];
        PublishedRevision = Hud.GetRevision();
        PublishedFocus = focus;
    }
    NSWindow* window = Parent.window;
    if (Hud.GetContext().GetFocused() == ModalHud::MESSAGE && Field.superview != nil)
    {
        if (window.firstResponder != Field)
        {
            [window makeFirstResponder:Field];
        }
    }
    else if (window.firstResponder == Field)
    {
        [window makeFirstResponder:Parent];
    }
}

- (InputResult)route:(Event)event
{
    const bool wasOpen = Hud.IsOpen();
    const ludus::foundation::usize confirms = Hud.GetConfirmedCount();
    const ludus::foundation::usize cancels = Hud.GetCancelledCount();
    const InputResult result = Hud.Route(event);
    if (!wasOpen && Hud.IsOpen())
    {
        Field.string = MakeString(Hud.GetDraft().GetText());
        [Field setSelectedRange:NSMakeRange(Field.string.length, 0)];
    }
    if (Hud.GetConfirmedCount() != confirms)
    {
        CompletionTime = NSProcessInfo.processInfo.systemUptime + 0.75;
        [[NSSound soundNamed:@"Glass"] play];
    }
    else if (Hud.GetCancelledCount() != cancels)
    {
        [[NSSound soundNamed:@"Tink"] play];
    }
    [self sync];
    return result;
}

- (BOOL)dispatchKey:(NSEvent*)event
{
    const ludus::foundation::uint32 key = event.keyCode;
    const ludus::foundation::usize keyCount = sizeof(PressedKeyboard) / sizeof(PressedKeyboard[0]);
    if (key >= keyCount)
    {
        return NO;
    }
    const bool isRelease = event.type == NSEventTypeKeyUp;
    if (!isRelease && event.isARepeat == NO && Hud.IsOpen())
    {
        if (key == kVK_F2)
        {
            Hud.ToggleGrouping();
            [self sync];
            (void)[self
                route:{.Kind = ludus::ui::EventKind::TextInput, .Control = key + 1, .Phase = ControlPhase::Press}];
            return YES;
        }
        if (key == kVK_F3)
        {
            Hud.RemoveOpener();
            [self sync];
            (void)[self
                route:{.Kind = ludus::ui::EventKind::TextInput, .Control = key + 1, .Phase = ControlPhase::Press}];
            return YES;
        }
        if (key == kVK_F4)
        {
            Hud.SetUnavailable(false);
            [self sync];
            (void)[self
                route:{.Kind = ludus::ui::EventKind::TextInput, .Control = key + 1, .Phase = ControlPhase::Press}];
            return YES;
        }
    }
    Event input;
    input.Control = key + 1;
    input.Phase = isRelease ? ControlPhase::Release : (event.isARepeat ? ControlPhase::Repeat : ControlPhase::Press);
    const bool isEditing = Hud.IsOpen() && Hud.GetContext().GetFocused() == ModalHud::MESSAGE;
    const bool isComposition = isEditing && Field.hasMarkedText;
    const bool isTextKey = isComposition || (isEditing && key != kVK_Tab && key != kVK_Escape && key != kVK_Return &&
                                             key != kVK_ANSI_KeypadEnter && key != kVK_PageUp && key != kVK_PageDown);
    const bool shouldPassToEditor = isRelease ? PressedKeyboard[key] != 0 : isTextKey;
    if (isRelease)
    {
        PressedKeyboard[key] = 0;
        input.Kind = ludus::ui::EventKind::TextInput;
    }
    else if (shouldPassToEditor)
    {
        if (event.isARepeat == NO)
        {
            PressedKeyboard[key] = 1;
        }
        input.Kind = ludus::ui::EventKind::TextInput;
    }
    else if (key == kVK_Tab)
    {
        input.Kind = (event.modifierFlags & NSEventModifierFlagShift) != 0 ? ludus::ui::EventKind::FocusPrevious
                                                                           : ludus::ui::EventKind::FocusNext;
    }
    else if (key == kVK_PageUp || key == kVK_PageDown)
    {
        input.Kind = ludus::ui::EventKind::Scroll;
        input.Target = ModalHud::DIALOG;
        input.ScrollDelta = key == kVK_PageUp ? -PAGE_SCROLL_POINTS : PAGE_SCROLL_POINTS;
    }
    else if (key == kVK_Escape)
    {
        input.Kind = ludus::ui::EventKind::Cancel;
    }
    else if (key == kVK_Return || key == kVK_ANSI_KeypadEnter || key == kVK_Space)
    {
        input.Kind = isEditing ? ludus::ui::EventKind::SemanticActivate : ludus::ui::EventKind::Activate;
        input.Target = isEditing ? ModalHud::CONFIRM : 0;
    }
    else if (key == kVK_LeftArrow)
    {
        input.Kind = ludus::ui::EventKind::FocusLeft;
    }
    else if (key == kVK_RightArrow)
    {
        input.Kind = ludus::ui::EventKind::FocusRight;
    }
    else if (key == kVK_UpArrow)
    {
        input.Kind = ludus::ui::EventKind::FocusUp;
    }
    else if (key == kVK_DownArrow)
    {
        input.Kind = ludus::ui::EventKind::FocusDown;
    }
    else
    {
        return NO;
    }
    const InputResult result = [self route:input];
    // Leave the native editing key with the field. Keep its physical ownership in Ui even if a later event closes it.
    return result.Consumed && !(shouldPassToEditor && isEditing) ? YES : NO;
}

- (void)pollController
{
    GCController* active = GCController.current;
    GCExtendedGamepad* pad = active.extendedGamepad;
    const bool pressed[] = {
        pad.dpad.left.pressed == YES,
        pad.dpad.right.pressed == YES,
        pad.dpad.up.pressed == YES,
        pad.dpad.down.pressed == YES,
        pad.buttonA.pressed == YES,
        pad.buttonB.pressed == YES,
        pad.leftShoulder.pressed == YES,
        pad.rightShoulder.pressed == YES,
    };
    constexpr ludus::ui::EventKind commands[] = {ludus::ui::EventKind::FocusLeft,
                                                 ludus::ui::EventKind::FocusRight,
                                                 ludus::ui::EventKind::FocusUp,
                                                 ludus::ui::EventKind::FocusDown,
                                                 ludus::ui::EventKind::Activate,
                                                 ludus::ui::EventKind::Cancel,
                                                 ludus::ui::EventKind::Scroll,
                                                 ludus::ui::EventKind::Scroll};
    constexpr uint64 CONTROL_BASE = 1024;
    ludus::foundation::uint32 buttons = 0;
    for (ludus::foundation::usize index = 0; index < sizeof(commands) / sizeof(commands[0]); ++index)
    {
        const ludus::foundation::uint32 bit = 1U << index;
        if ((ControllerButtons & bit) != 0 && (!pressed[index] || Controller != active))
        {
            (void)[self
                route:{.Kind = commands[index], .Control = CONTROL_BASE + index, .Phase = ControlPhase::Release}];
        }
        if (pressed[index])
        {
            buttons |= bit;
            if (Controller == active && (ControllerButtons & bit) == 0)
            {
                const bool isDefault = commands[index] == ludus::ui::EventKind::Activate &&
                                       Hud.GetContext().GetFocused() == ModalHud::MESSAGE;
                Event command{.Kind = isDefault ? ludus::ui::EventKind::SemanticActivate : commands[index],
                              .Control = CONTROL_BASE + index,
                              .Phase = ControlPhase::Press,
                              .Target = isDefault ? ModalHud::CONFIRM : 0};
                if (command.Kind == ludus::ui::EventKind::Scroll)
                {
                    command.Target = ModalHud::DIALOG;
                    command.ScrollDelta =
                        index + 1 == sizeof(commands) / sizeof(commands[0]) ? PAGE_SCROLL_POINTS : -PAGE_SCROLL_POINTS;
                }
                (void)[self route:command];
            }
        }
    }
    ControllerButtons = buttons;
    Controller = active;
}
@end

namespace ludus::sandbox
{
namespace
{
bool RouteAccessibility(void* contextOrNull, Event event) noexcept
{
    LudusSandboxModalSession* session = (__bridge LudusSandboxModalSession*)contextOrNull;
    const InputResult result = [session route:event];
    if (event.Kind == ludus::ui::EventKind::SemanticScrollIntoView)
    {
        return result.Consumed;
    }
    return event.Kind == ludus::ui::EventKind::SemanticFocus ? result.Focused == event.Target
                                                             : result.Activated == event.Target;
}
} // namespace

CocoaModalHud::~CocoaModalHud() noexcept
{
    Detach();
}

void CocoaModalHud::Attach(void* viewOrNull) noexcept
{
    if (viewOrNull == nullptr || mSessionOrNull != nullptr)
    {
        return;
    }
    NSView* parent = (__bridge NSView*)viewOrNull;
    LudusSandboxModalSession* session = [[LudusSandboxModalSession alloc] init];
    if (!session->Hud.Initialize() ||
        session->Accessibility.TryAttach(viewOrNull, RouteAccessibility, (__bridge void*)session) != Status::Ok)
    {
        return;
    }
    session->Parent = parent;
    session->Paint = [[LudusSandboxModalView alloc] initWithFrame:parent.bounds];
    session->Paint.hud = &session->Hud;
    session->Paint.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [parent addSubview:session->Paint positioned:NSWindowBelow relativeTo:nil];
    session->Field = [[LudusSandboxMessageView alloc] initWithFrame:NSZeroRect];
    session->Field.hud = &session->Hud;
    session->Field.richText = NO;
    session->Field.importsGraphics = NO;
    session->Field.allowsUndo = NO;
    session->Field.font = [NSFont systemFontOfSize:14];
    session->Field.textContainerInset = NSMakeSize(5, 5);
    session->Accessibility.BindTextField(ModalHud::MESSAGE, (__bridge void*)session->Field);

    __weak LudusSandboxModalSession* weakSession = session;
    const NSEventMask events = NSEventMaskKeyDown | NSEventMaskKeyUp | NSEventMaskLeftMouseDown |
                               NSEventMaskLeftMouseUp | NSEventMaskScrollWheel;
    session->KeyMonitor = [NSEvent
        addLocalMonitorForEventsMatchingMask:events
                                     handler:^NSEvent*(NSEvent* event) {
                                       LudusSandboxModalSession* active = weakSession;
                                       if (active == nil || event.window != active->Parent.window)
                                       {
                                           return event;
                                       }
                                       if (event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp)
                                       {
                                           return [active dispatchKey:event] == YES ? nil : event;
                                       }
                                       const NSPoint fieldPoint = [active->Field convertPoint:event.locationInWindow
                                                                                     fromView:nil];
                                       const bool isFieldHit = active->Field.superview != nil &&
                                                               NSPointInRect(fieldPoint, active->Field.bounds);
                                       if (event.type == NSEventTypeLeftMouseDown)
                                       {
                                           active->HasFieldPointer = isFieldHit ? YES : NO;
                                       }
                                       const NSPoint point = [active->Paint convertPoint:event.locationInWindow
                                                                                fromView:nil];
                                       const ludus::ui::EventKind kind =
                                           event.type == NSEventTypeScrollWheel     ? ludus::ui::EventKind::Scroll
                                           : event.type == NSEventTypeLeftMouseDown ? ludus::ui::EventKind::PointerDown
                                                                                    : ludus::ui::EventKind::PointerUp;
                                       const InputResult result =
                                           [active route:{.Kind = kind,
                                                          .X = static_cast<float32>(point.x),
                                                          .Y = static_cast<float32>(point.y),
                                                          .ScrollDelta = static_cast<float32>(-event.scrollingDeltaY)}];
                                       if (kind == ludus::ui::EventKind::PointerUp && active->HasFieldPointer == YES)
                                       {
                                           active->HasFieldPointer = NO;
                                           return isFieldHit ? event : nil;
                                       }
                                       return result.Consumed &&
                                                      !(kind == ludus::ui::EventKind::PointerDown && isFieldHit)
                                                  ? nil
                                                  : event;
                                     }];
    session->ResignObserver =
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification
                                                        object:parent.window
                                                         queue:nil
                                                    usingBlock:^(NSNotification*) {
                                                      LudusSandboxModalSession* active = weakSession;
                                                      if (active != nil)
                                                      {
                                                          (void)active->Hud.Route({ludus::ui::EventKind::FocusLost});
                                                          for (ludus::foundation::uint32& key : active->PressedKeyboard)
                                                          {
                                                              key = 0;
                                                          }
                                                          active->Controller = nil;
                                                      }
                                                    }];
    mSessionOrNull = (__bridge_retained void*)session;
    Tick();
}

void CocoaModalHud::Detach() noexcept
{
    if (mSessionOrNull != nullptr)
    {
        LudusSandboxModalSession* session = (__bridge_transfer LudusSandboxModalSession*)mSessionOrNull;
        mSessionOrNull = nullptr;
        [NSEvent removeMonitor:session->KeyMonitor];
        [NSNotificationCenter.defaultCenter removeObserver:session->ResignObserver];
        session->Accessibility.Detach();
        [session->Paint removeFromSuperview];
    }
}

void CocoaModalHud::Tick() noexcept
{
    LudusSandboxModalSession* session = (__bridge LudusSandboxModalSession*)mSessionOrNull;
    if (session == nil)
    {
        return;
    }
    const NSSize extent = session->Parent.bounds.size;
    session->Hud.Resize({0, 0, static_cast<float32>(extent.width), static_cast<float32>(extent.height)});
    if (session->Parent.window.isKeyWindow)
    {
        [session pollController];
    }
    if (session->CompletionTime > 0 && NSProcessInfo.processInfo.systemUptime >= session->CompletionTime)
    {
        session->CompletionTime = 0;
        session->Hud.ShowCompleted();
    }
    [session sync];
}
} // namespace ludus::sandbox
