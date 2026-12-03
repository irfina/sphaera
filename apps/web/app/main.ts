// Entry point of the web app. The page itself (empty state, menu, canvas) is phase-03 T6;
// for now this proves the module loads and reports what the renderer will need.
import "../core/src/index.ts";

const gl = document.createElement("canvas").getContext("webgl2");
document.documentElement.dataset["webgl2"] = gl ? "yes" : "no";
document.documentElement.dataset["ready"] = "yes";
