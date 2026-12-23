// O que muda no Firefox por ele ser um processo só, numa máquina em wasm.
pref("network.process.enabled", false);
pref("network.http.network_access_on_socket_process.enabled", false);
pref("media.rdd-process.enabled", false);
pref("media.utility-process.enabled", false);
pref("layers.gpu-process.enabled", false);
pref("extensions.webextensions.remote", false);
pref("fission.autostart", false);
pref("dom.ipc.processPrelaunch.enabled", false);
pref("gfx.webrender.software", true);
// Só serve para dividir folhas de estilo entre processos.
pref("layout.css.shared-memory-ua-sheets.enabled", false);
pref("layout.css.stylo-threads", 1);
pref("browser.shell.checkDefaultBrowser", false);
pref("datareporting.policy.dataSubmissionEnabled", false);
pref("toolkit.telemetry.enabled", false);
pref("app.normandy.enabled", false);
