#pragma once

#include "ui/modal_hud.h"

namespace ludus::sandbox
{
class CocoaModalHud final
{
public:
    CocoaModalHud() noexcept = default;
    ~CocoaModalHud() noexcept;
    CocoaModalHud(const CocoaModalHud&) = delete;
    CocoaModalHud& operator=(const CocoaModalHud&) = delete;

    void Attach(void* viewOrNull) noexcept;
    void Detach() noexcept;
    void Tick() noexcept;

private:
    void* mSessionOrNull = nullptr;
};
} // namespace ludus::sandbox
