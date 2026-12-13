#include "ui/modal_hud.h"

#include <ludus/foundation/math/scalar.hpp>

#include <string_view>

namespace ludus::sandbox
{
namespace
{
using namespace ui;
using foundation::BorrowedView;
using foundation::math::Clamp;
using foundation::math::Max;
using foundation::math::Min;

constexpr WidgetId EXPLANATION = 104;
constexpr WidgetId SECOND_INSTRUCTION = 105;
constexpr WidgetId ACTIONS = 107;
constexpr WidgetId UNAVAILABLE = 108;
constexpr WidgetId OUTCOME = 111;
constexpr WidgetId SEPARATOR = 112;
constexpr usize CAPACITY = 12;
constexpr std::string_view INITIAL_MESSAGE = "cafe\u0301 by the dock; cafe\u0301 near \u05D4\u05E0\u05DE\u05DC";
constexpr std::string_view BEFORE_FIELD = "Enter a short direction for the crew. Review the wording before sending it.";
constexpr std::string_view BEFORE_ACTION =
    "Confirm sends this draft to the crew. Cancel discards the draft and returns to the game.";
constexpr std::string_view CONTINUOUS =
    "Enter a short direction for the crew. Review the wording before sending it. "
    "Confirm sends this draft to the crew. Cancel discards the draft and returns to the game.";

BorrowedView<const char> GetBytes(std::string_view text) noexcept
{
    return {text.data(), text.size()};
}

Element MakeElement(WidgetId id, Role role, std::string_view label, Rect bounds, usize parent = kRoot) noexcept
{
    Element element;
    element.Id = id;
    element.Parent = parent;
    element.SemanticRole = role;
    element.Name = GetBytes(label);
    element.Placement.Width = {bounds.Width, Unit::Pixels};
    element.Placement.Height = {bounds.Height, Unit::Pixels};
    element.Placement.OffsetX = bounds.X;
    element.Placement.OffsetY = bounds.Y;
    return element;
}
} // namespace

bool ModalHud::Initialize() noexcept
{
    if (mContext.TryInitialize(CAPACITY) != ui::Status::Ok)
    {
        return false;
    }
    Publish();
    return mContext.TryFocus(OPEN);
}

void ModalHud::Resize(ui::Rect viewport) noexcept
{
    if (viewport.Width != mViewport.Width || viewport.Height != mViewport.Height)
    {
        mViewport = viewport;
        Publish();
    }
}

void ModalHud::Publish() noexcept
{
    const float32 width = Clamp(mViewport.Width, 1.0F, 520.0F);
    const float32 y = 52;
    // The group label takes the first 24 pixels of Message actions; the buttons start below it.
    constexpr float32 contentHeight = 378;
    const float32 height = Max(1.0F, Min(contentHeight, mViewport.Height - y - 8));
    const float32 contentWidth = Max(1.0F, width - 32);
    const float32 buttonWidth = Max(1.0F, (contentWidth - 8) / 2);
    const float32 x = Max(0.0F, (mViewport.Width - width) / 2);

    constexpr usize dialogIndex = 2;
    constexpr usize actionsIndex = 6;
    Element elements[CAPACITY] = {
        MakeElement(OPEN, Role::Button, "Open crew message", {12, 12, 166, 32}),
        MakeElement(FALLBACK, Role::Button, "Return to game", {188, 12, 134, 32}),
        MakeElement(DIALOG, Role::Dialog, "Crew message", {x, y, width, height}),
        MakeElement(EXPLANATION,
                    Role::Text,
                    mHasGroups ? BEFORE_FIELD : CONTINUOUS,
                    {16, 44, contentWidth, mHasGroups ? 72.0F : 88.0F},
                    dialogIndex),
        MakeElement(SECOND_INSTRUCTION, Role::Text, BEFORE_ACTION, {16, 112, contentWidth, 76}, dialogIndex),
        MakeElement(MESSAGE, Role::TextField, "Message", {16, 190, contentWidth, 44}, dialogIndex),
        MakeElement(ACTIONS, Role::Group, "Message actions", {16, 246, contentWidth, 116}, dialogIndex),
        MakeElement(UNAVAILABLE, Role::Button, "Keep editing", {0, 28, buttonWidth, 32}, actionsIndex),
        MakeElement(CANCEL, Role::Button, "Cancel", {0, 72, buttonWidth, 32}, actionsIndex),
        MakeElement(CONFIRM, Role::Button, "Confirm", {buttonWidth + 8, 72, buttonWidth, 32}, actionsIndex),
        MakeElement(OUTCOME, Role::Status, "Message status", {12, 52, contentWidth, 28}),
        MakeElement(SEPARATOR, Role::Decoration, {}, {16, 240, contentWidth, 1}, dialogIndex),
    };
    elements[0].Visible = mHasOpener;
    elements[dialogIndex].Visible = mIsOpen;
    elements[dialogIndex].ScrollMaximum = Max(0.0F, contentHeight - height);
    mScroll = Min(mScroll, elements[dialogIndex].ScrollMaximum);
    elements[dialogIndex].ScrollOffset = mScroll;
    elements[4].Visible = mHasGroups;
    elements[5].Value = mDraft.GetText();
    elements[7].Enabled = !mIsUnavailable;
    elements[10].Visible = !mIsOpen;
    switch (mFeedback)
    {
        case Feedback::Ready:
            elements[10].Value = GetBytes("Ready to write a message.");
            break;
        case Feedback::Pending:
            elements[10].Value = GetBytes("Sending the message.");
            break;
        case Feedback::Completed:
            elements[10].Value = GetBytes("Message sent. You can open a new draft.");
            break;
        case Feedback::Cancelled:
            elements[10].Value = GetBytes("Draft discarded. You can open a new draft.");
            break;
    }
    const DocumentOptions options = mIsOpen ? DocumentOptions{
        .Modal = DIALOG,
        .InitialFocus = MESSAGE,
        .FallbackFocus = FALLBACK,
        .Cancel = CANCEL,
    } : DocumentOptions{};
    if (mContext.TrySetDocument(elements, {mViewport}, options) == ui::Status::Ok)
    {
        ++mRevision;
    }
}

ui::InputResult ModalHud::Route(ui::Event event) noexcept
{
    InputResult result = mContext.Route(event);
    if (result.Scroll.Panel == DIALOG)
    {
        mScroll = result.Scroll.Offset;
        Publish();
    }
    if (result.Activated == OPEN)
    {
        (void)mDraft.TrySetText(GetBytes(INITIAL_MESSAGE));
        mScroll = 0;
        mIsOpen = true;
        Publish();
        // The field can be below the fold at the narrow test extent.
        const InputResult reveal = mContext.Route({.Kind = EventKind::SemanticFocus, .Target = MESSAGE});
        if (reveal.Scroll.Panel == DIALOG)
        {
            mScroll = reveal.Scroll.Offset;
            Publish();
        }
    }
    else if (result.Activated == CONFIRM && mDraft.GetComposition().IsActive == false)
    {
        (void)mResult.TrySetText(mDraft.GetText());
        ++mConfirmedCount;
        mFeedback = Feedback::Pending;
        mIsOpen = false;
        Publish();
    }
    else if (result.Activated == CANCEL)
    {
        ++mCancelledCount;
        mDraft.CancelComposition();
        mFeedback = Feedback::Cancelled;
        mIsOpen = false;
        Publish();
    }
    else if (result.Activated == UNAVAILABLE)
    {
        const InputResult reveal = mContext.Route({.Kind = EventKind::SemanticFocus, .Target = MESSAGE});
        if (reveal.Scroll.Panel == DIALOG)
        {
            mScroll = reveal.Scroll.Offset;
            Publish();
        }
    }
    else if (result.Activated == FALLBACK)
    {
        mHasOpener = true;
        Publish();
        (void)mContext.TryFocus(OPEN);
    }
    result.Focused = mContext.GetFocused();
    return result;
}

void ModalHud::ShowCompleted() noexcept
{
    if (mFeedback == Feedback::Pending)
    {
        mFeedback = Feedback::Completed;
        Publish();
    }
}

void ModalHud::RemoveOpener() noexcept
{
    mHasOpener = false;
    Publish();
}

void ModalHud::ToggleGrouping() noexcept
{
    mHasGroups = !mHasGroups;
    Publish();
}

void ModalHud::SetUnavailable(bool isUnavailable) noexcept
{
    mIsUnavailable = isUnavailable;
    Publish();
}
} // namespace ludus::sandbox
