#pragma once

#include <ludus/ui/context.h>
#include <ludus/ui/text_edit.h>

namespace ludus::sandbox
{
class ModalHud final
{
public:
    static constexpr ui::WidgetId OPEN = 101;
    static constexpr ui::WidgetId FALLBACK = 102;
    static constexpr ui::WidgetId DIALOG = 103;
    static constexpr ui::WidgetId MESSAGE = 106;
    static constexpr ui::WidgetId CANCEL = 109;
    static constexpr ui::WidgetId CONFIRM = 110;

    [[nodiscard]] bool Initialize() noexcept;
    void Resize(ui::Rect viewport) noexcept;
    [[nodiscard]] ui::InputResult Route(ui::Event event) noexcept;
    void ShowCompleted() noexcept;
    void RemoveOpener() noexcept;
    void ToggleGrouping() noexcept;
    void SetUnavailable(bool isUnavailable) noexcept;

    [[nodiscard]] const ui::Context& GetContext() const noexcept
    {
        return mContext;
    }
    [[nodiscard]] ui::TextEdit& GetDraft() noexcept
    {
        return mDraft;
    }
    [[nodiscard]] const ui::TextEdit& GetResult() const noexcept
    {
        return mResult;
    }
    [[nodiscard]] bool IsOpen() const noexcept
    {
        return mIsOpen;
    }
    [[nodiscard]] foundation::usize GetConfirmedCount() const noexcept
    {
        return mConfirmedCount;
    }
    [[nodiscard]] foundation::usize GetCancelledCount() const noexcept
    {
        return mCancelledCount;
    }
    void Publish() noexcept;
    [[nodiscard]] foundation::uint64 GetRevision() const noexcept
    {
        return mRevision;
    }

private:
    enum class Feedback : foundation::uint8
    {
        Ready,
        Pending,
        Completed,
        Cancelled
    };
    ui::Context mContext;
    ui::TextEdit mDraft;
    ui::TextEdit mResult;
    ui::Rect mViewport{0, 0, 800, 600};
    foundation::float32 mScroll = 0;
    foundation::uint64 mRevision = 0;
    foundation::usize mConfirmedCount = 0;
    foundation::usize mCancelledCount = 0;
    Feedback mFeedback = Feedback::Ready;
    bool mIsOpen = false;
    bool mHasOpener = true;
    bool mHasGroups = true;
    bool mIsUnavailable = true;
};
} // namespace ludus::sandbox
