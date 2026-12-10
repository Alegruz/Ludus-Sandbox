#include "ui/modal_hud.h"

#include <cstdio>
#include <string_view>

namespace
{
using namespace ludus::ui;
using ludus::sandbox::ModalHud;

constexpr uint64 ENTER = 1;
constexpr uint64 CONTROLLER = 2;

Event Input(EventKind kind, uint64 control, ControlPhase phase = ControlPhase::Press) noexcept
{
    return {.Kind = kind, .Control = control, .Phase = phase};
}

bool RunJourney(ModalHud& inoutHud, bool shouldConfirm) noexcept
{
    const uint64 opening = shouldConfirm ? ENTER : CONTROLLER;
    const uint64 closing = shouldConfirm ? CONTROLLER : ENTER;
    if (inoutHud.Route(Input(EventKind::Activate, opening)).Activated != ModalHud::OPEN ||
        inoutHud.GetContext().GetFocused() != ModalHud::MESSAGE ||
        !inoutHud.Route(Input(EventKind::Activate, opening, ControlPhase::Release)).Consumed)
    {
        return false;
    }
    if (shouldConfirm)
    {
        if (inoutHud.Route({EventKind::FocusDown}).Focused != ModalHud::CANCEL ||
            inoutHud.Route({EventKind::FocusRight}).Focused != ModalHud::CONFIRM)
        {
            return false;
        }
    }
    const EventKind action = shouldConfirm ? EventKind::Activate : EventKind::Cancel;
    const WidgetId expected = shouldConfirm ? ModalHud::CONFIRM : ModalHud::CANCEL;
    const InputResult result = inoutHud.Route(Input(action, closing));
    return result.Consumed && result.Activated == expected && !inoutHud.IsOpen() &&
           inoutHud.GetContext().GetFocused() == ModalHud::OPEN &&
           inoutHud.Route(Input(action, closing, ControlPhase::Repeat)).Activated == 0 &&
           inoutHud.Route(Input(action, closing, ControlPhase::Release)).Consumed;
}
} // namespace

int main()
{
    ModalHud hud;
    if (!hud.Initialize())
    {
        return 1;
    }
    hud.Resize({0, 0, 320, 260});
    if (!RunJourney(hud, false) || !RunJourney(hud, true) || hud.GetConfirmedCount() != 1 ||
        hud.GetCancelledCount() != 1)
    {
        return 2;
    }
    hud.ShowCompleted();
    if (hud.GetContext().GetFocused() != ModalHud::OPEN ||
        hud.Route({.Kind = EventKind::SemanticActivate, .Target = ModalHud::OPEN}).Activated != ModalHud::OPEN)
    {
        return 3;
    }
    hud.ToggleGrouping();
    hud.RemoveOpener();
    if (hud.Route({.Kind = EventKind::SemanticActivate, .Target = ModalHud::CANCEL}).Activated != ModalHud::CANCEL ||
        hud.GetContext().GetFocused() != ModalHud::FALLBACK)
    {
        return 4;
    }
    std::puts("Keyboard/controller handoff, native action route, narrow scroll, and opener fallback passed.");
    return 0;
}
