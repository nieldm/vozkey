import { ButtonItem, PanelSection, PanelSectionRow, ToggleField, Router, staticClasses } from "@decky/ui";
import { callable, definePlugin } from "@decky/api";
import { useEffect, useState } from "react";
import { FaMicrophone } from "react-icons/fa";

// The backend reads the controller (hidraw) and writes push-to-talk to the board.
type Button = { bit: number; label: string };
type Settings = { button: Button; enabled: boolean };

const getSettings = callable<[], Settings>("get_settings");
const setSettings = callable<[Partial<Settings>], Settings>("set_settings");
const status = callable<[], { connected: boolean; error?: string }>("status");
const learn = callable<[], Button | null>("learn");
const setFocus = callable<[string], { ok: boolean }>("set_focus");

const DEFAULT_BUTTON: Button = { bit: 42, label: "R4" };
let focus = "";
let ticks = 0;

function currentApp(): string {
  return Router.MainRunningApp?.display_name ?? "Steam";
}

// Every 2 s; resent every 30 s too, so a board that restarted learns it again.
function pollFocus() {
  const app = currentApp();
  ticks = (ticks + 1) % 15;
  if (app !== focus || ticks === 0) {
    focus = app;
    setFocus(app);
  }
}

function Content() {
  const [settings, setLocal] = useState<Settings | null>(null);
  const [connected, setConnected] = useState<boolean | null>(null);
  const [learning, setLearning] = useState(false);

  useEffect(() => {
    getSettings().then(setLocal);
    status().then((s) => setConnected(s.connected));
  }, []);

  const save = async (patch: Partial<Settings>) => setLocal(await setSettings(patch));

  const assign = async () => {
    setLearning(true);
    await learn();
    setLearning(false);
    setLocal(await getSettings());
  };

  return (
    <PanelSection title="Push to talk">
      <PanelSectionRow>
        <div>{connected === null ? "Comprobando…" : connected ? "VozKey conectado" : "VozKey no conectado"}</div>
      </PanelSectionRow>
      {settings && (
        <>
          <PanelSectionRow>
            <ToggleField label="Activado" checked={settings.enabled} onChange={(v) => save({ enabled: v })} />
          </PanelSectionRow>
          <PanelSectionRow>
            <ButtonItem layout="below" onClick={assign} disabled={learning}
              description={`Botón actual: ${settings.button.label}`}>
              {learning ? "Pulsa el botón que quieras…" : "Asignar botón"}
            </ButtonItem>
          </PanelSectionRow>
          <PanelSectionRow>
            <ButtonItem layout="below" onClick={() => save({ button: DEFAULT_BUTTON })}>Volver a R4</ButtonItem>
          </PanelSectionRow>
        </>
      )}
      <PanelSectionRow>
        <div>En foco: {focus || currentApp()}</div>
      </PanelSectionRow>
    </PanelSection>
  );
}

export default definePlugin(() => {
  const timer = setInterval(pollFocus, 2000);
  pollFocus();
  return {
    name: "VozKey",
    titleView: <div className={staticClasses.Title}>VozKey</div>,
    content: <Content />,
    icon: <FaMicrophone />,
    onDismount() {
      clearInterval(timer);
    },
  };
});
