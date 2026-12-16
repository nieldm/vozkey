import { ButtonItem, PanelSection, PanelSectionRow, ToggleField, Router, staticClasses } from "@decky/ui";
import { callable, definePlugin, toaster } from "@decky/api";
import { useEffect, useState } from "react";
import { FaMicrophone } from "react-icons/fa";
import { Binding, ButtonState, DEFAULT_BINDING, isPressed, newlyPressed } from "./buttons";

type Settings = { button: Binding; enabled: boolean };
type Result = { ok: boolean; error?: string };

const getSettings = callable<[], Settings>("get_settings");
const setSettings = callable<[Partial<Settings>], Settings>("set_settings");
const status = callable<[], { connected: boolean; error?: string }>("status");
const ptt = callable<[boolean], Result>("ptt");
const setFocus = callable<[string], Result>("set_focus");

// Shared between the controller listener (always on) and the panel (only while open).
const state = {
  settings: { button: DEFAULT_BINDING, enabled: true } as Settings,
  pressed: false,
  learning: null as ((b: Binding) => void) | null,
  last: { ulButtons: 0, ulUpperButtons: 0 } as ButtonState,
  focus: "",
};

function onControllerChanges(changes: ButtonState[]) {
  for (const now of changes) {
    if (state.learning) {
      const b = newlyPressed(state.last, now);
      if (b) {
        const done = state.learning;
        state.learning = null;
        done(b);
      }
    } else if (state.settings.enabled) {
      const down = isPressed(now, state.settings.button);
      if (down !== state.pressed) {
        state.pressed = down;
        ptt(down).then((r) => {
          if (!r.ok) toaster.toast({ title: "VozKey", body: r.error ?? "Error" });
        });
      }
    }
    state.last = { ulButtons: now.ulButtons, ulUpperButtons: now.ulUpperButtons };
  }
}

function currentApp(): string {
  return Router.MainRunningApp?.display_name ?? "Steam";
}

function pollFocus() {
  const app = currentApp();
  if (app !== state.focus) {
    state.focus = app;
    setFocus(app);
  }
}

function Content() {
  const [settings, setLocal] = useState<Settings>(state.settings);
  const [connected, setConnected] = useState<boolean | null>(null);
  const [learning, setLearning] = useState(false);

  useEffect(() => {
    getSettings().then((s) => { state.settings = s; setLocal(s); });
    status().then((s) => setConnected(s.connected));
  }, []);

  const save = async (patch: Partial<Settings>) => {
    const s = await setSettings(patch);
    state.settings = s;
    setLocal(s);
  };

  const learn = () => {
    setLearning(true);
    state.learning = (b) => { setLearning(false); save({ button: b }); };
  };

  return (
    <PanelSection title="Push to talk">
      <PanelSectionRow>
        <div>{connected === null ? "Comprobando…" : connected ? "VozKey conectado" : "VozKey no conectado"}</div>
      </PanelSectionRow>
      <PanelSectionRow>
        <ToggleField label="Activado" checked={settings.enabled} onChange={(v) => save({ enabled: v })} />
      </PanelSectionRow>
      <PanelSectionRow>
        <ButtonItem layout="below" onClick={learn} description={`Botón actual: ${settings.button.label}`}>
          {learning ? "Pulsa el botón que quieras…" : "Asignar botón"}
        </ButtonItem>
      </PanelSectionRow>
      <PanelSectionRow>
        <ButtonItem layout="below" onClick={() => save({ button: DEFAULT_BINDING })}>
          Volver a R4
        </ButtonItem>
      </PanelSectionRow>
      <PanelSectionRow>
        <div>En foco: {state.focus || currentApp()}</div>
      </PanelSectionRow>
    </PanelSection>
  );
}

export default definePlugin(() => {
  getSettings().then((s) => { state.settings = s; });
  const input = SteamClient.Input.RegisterForControllerStateChanges(onControllerChanges);
  const timer = setInterval(pollFocus, 2000);
  pollFocus();
  return {
    name: "VozKey",
    titleView: <div className={staticClasses.Title}>VozKey</div>,
    content: <Content />,
    icon: <FaMicrophone />,
    onDismount() {
      input.unregister();
      clearInterval(timer);
      if (state.pressed) ptt(false);
    },
  };
});
