// Runs src/octavio.js under Node with a stand-in for the RTI runtime
// (TCP, Timer, Config, SystemVars, System), connected to a real device.
//   node test/harness.js <device-ip> [port]
const net = require("net");
const fs = require("fs");
const vm = require("vm");
const host = process.argv[2] || "192.168.1.50";
const port = Number(process.argv[3]) || 0; // default: the driver's port (23)
const vars = {};
const events = [];

class TCP {
  constructor(rx) { this.rx = rx; }
  Open(h, p) {
    this.sock = net.connect(port || p, h, () => this.OnConnectFunc && this.OnConnectFunc());
    this.sock.setEncoding("latin1");
    this.sock.on("data", (d) => this.rx(d));
    this.sock.on("error", () => this.OnConnectFailedFunc && this.OnConnectFailedFunc());
    this.sock.on("close", () => this.OnDisconnectFunc && this.OnDisconnectFunc());
  }
  Write(d) { this.sock.write(d); return true; }
  Close() { if (this.sock) { this.sock.removeAllListeners("close"); this.sock.destroy(); } }
}
class Timer {
  Start(cb, ms) { this.Stop(); this.t = setTimeout(cb, ms); }
  Stop() { clearTimeout(this.t); }
}
const ctx = {
  TCP, Timer, Math, Date, Number, isNaN, parseInt,
  Config: { Get: (k) => ({ IPAddress: host, Token: process.env.OCTAVIO_PASSWORD || "", DebugTrace: "false" })[k] },
  SystemVars: { Write: (k, v) => { vars[k] = v; return true; }, Read: (k) => vars[k] },
  System: { Print: (s) => process.stdout.write(s), SignalEvent: (e) => events.push(e) },
};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(__dirname + "/../src/octavio.js", "utf8"), ctx);

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const show = (label) => console.log(label.padEnd(26), JSON.stringify({
  conn: vars.Connected, power: vars.Power, vol: vars.Volume, mute: vars.Mute, input: vars.Input,
  preset: vars.Preset, name: vars.PresetName, p1: vars.Preset1Active, night: vars.Night, health: vars.HealthOK }));
(async () => {
  await wait(1500);
  show("connected");
  console.log("preset names:", vars.Preset1Name, "|", vars.Preset2Name, "|", vars.Preset3Name, "| events", events.join(","));
  const vol0 = vars.Volume;
  const step = async (label, fn, ms) => { fn(); await wait(ms || 1000); show(label); };
  const pick = (...keys) => JSON.stringify(Object.fromEntries(keys.map((k) => [k, vars[k]])));
  const media = () => console.log("   ", pick("Playing", "Title", "Artist", "Album"));
  const settings = () => console.log("   ", pick("MaxVolume", "PowerOnVolume", "PowerOnVolumeLast", "BootPreset",
    "AutoPreset_spdif", "AutoPreset_stream", "InputFormat", "SpatialAlgorithm", "THXActive", "THXAvailable"));
  media();
  settings();
  await step("Playback pause", () => ctx.Playback("pause"));
  media();
  await step("Playback toggle", () => ctx.Playback("toggle"));
  media();
  await step("SetMaxVolume 80", () => ctx.SetMaxVolume("80"));
  await step("SetPowerOnVolume 25", () => ctx.SetPowerOnVolume(25));
  settings();
  await step("PowerOnVolumePrevious", () => ctx.PowerOnVolumePrevious());
  await step("SetBootPreset 1", () => ctx.SetBootPreset("1"));
  await step("SetAutoPreset spdif 2", () => ctx.SetAutoPreset("spdif", "2"));
  settings();
  await step("SetSpatialAlgorithm thx", () => ctx.SetSpatialAlgorithm("thx"), 8000);
  settings();
  await step("SetSpatialAlgorithm ircam", () => ctx.SetSpatialAlgorithm("ircam"), 8000);
  await step("restore settings", () => {
    ctx.SetMaxVolume(100); ctx.SetBootPreset("none"); ctx.SetAutoPreset("spdif", "none");
  });
  settings();
  await step("SetVolume 30", () => ctx.SetVolume("30"));
  await step("VolumeUp x3 (held)", () => { ctx.VolumeUp(); ctx.VolumeUp(); ctx.VolumeUp(); });
  await step("VolumeDown", () => ctx.VolumeDown());
  await step("SetMute toggle", () => ctx.SetMute("toggle"));
  await step("SetMute off", () => ctx.SetMute("off"));
  await step("SelectPreset 1", () => ctx.SelectPreset(1));
  await step("SelectPreset 2", () => ctx.SelectPreset("2"));
  await step("SetNightMode on", () => ctx.SetNightMode("on"));
  await step("SetNightMode off", () => ctx.SetNightMode("off"));
  await step("SelectInput aux1", () => ctx.SelectInput("aux1"));
  await step("SelectInput aux2", () => ctx.SelectInput("aux2"));
  await step("restore volume", () => ctx.SetVolume(vol0));
  process.exit(0);
})();
