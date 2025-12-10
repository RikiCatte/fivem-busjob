(() => {
    const root = document.getElementById("ui-root");
    const doorBtn = document.getElementById("btn-doors");
    const doorText = document.getElementById("door-text");
    const onBtn = document.getElementById("btn-on");
    const offBtn = document.getElementById("btn-off");
    const modeCold = document.getElementById("mode-cold");
    const modeWarm = document.getElementById("mode-warm");
    const tempEl = document.getElementById("temp-value");
    const deviceState = document.getElementById("device-state");
    const keepStable = document.getElementById("keep-stable");
    const menuHelper = document.getElementById("menu-helper");
    const panel = document.getElementById("panel");

    let powered = false;
    let doorsOpen = false;
    let openDoorsLabel = "APRI PORTE";
    let closeDoorsLabel = "CHIUDI PORTE";
    let mode = null; // 'cold' | 'warm' | null
    let temp = 24.5;

    console.log('[busjob-ui] script.js loaded');

    function resourceName() {
        try {
            return GetParentResourceName();
        } catch (e) {
            return "my_climate_ui";
        }
    }
    function nuiSend(payload) {
        fetch(`https://${resourceName()}/ui_action`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(payload),
        }).catch(() => { });
    }

    const style = document.createElement("style");
    document.head.appendChild(style);

    function applyState() {
        doorBtn.dataset.open = String(doorsOpen);
        doorText.textContent = doorsOpen ? closeDoorsLabel : openDoorsLabel;
        deviceState.textContent = powered
            ? "Temperatura OK"
            : "Aria condizionata spenta";
        onBtn.classList.toggle("disabled", powered);
        offBtn.classList.toggle("disabled", !powered);
        if (!powered) mode = null;
        modeCold.dataset.active = String(mode === "cold");
        modeWarm.dataset.active = String(mode === "warm");

        tempEl.textContent = temp.toFixed(1);
        const state = stateFromTemp(temp);
        panel.dataset.temp = state;
    }

    function stateFromTemp(t) {
        const ideal = 25;
        const diff = t - ideal;
        const range = 5; // up to ±10° influence range
        const norm = Math.min(Math.abs(diff) / range, 1);
        const white = [255, 255, 255];
        const coldC = [76, 177, 255]; // cyan-blue
        const warmC = [255, 140, 66]; // orange

        function mix(c1, c2, f) {
            return c1.map((v, i) => Math.round(v + (c2[i] - v) * f));
        }

        if (Math.abs(diff) <= 2) {
            panel.style.setProperty("--accent-current", "white");
            panel.style.setProperty("--glow", "rgba(255,255,255,.25)");
            panel.style.setProperty(
                "--thermo-grad",
                "linear-gradient(180deg, #fff, #eaeaea)"
            );
            return "neutral";
        }

        const color = diff < -2 ? mix(white, coldC, norm) : mix(white, warmC, norm);
        const hex = `rgb(${color.join(",")})`;
        const grad =
            diff < -2
                ? `linear-gradient(180deg, #c8f3ff, ${hex})`
                : `linear-gradient(180deg, #ffd7b0, ${hex})`;
        const glow =
            diff < -2
                ? `rgba(${color[0]},${color[1]},${color[2]},.25)`
                : `rgba(${color[0]},${color[1]},${color[2]},.25)`;

        panel.style.setProperty("--accent-current", hex);
        panel.style.setProperty("--glow", glow);
        panel.style.setProperty("--thermo-grad", grad);

        return diff < -2 ? "cold" : "warm";
    }

    doorBtn.addEventListener("click", () => {
        doorsOpen = !doorsOpen;
        applyState();
        nuiSend({ type: "doors", open: doorsOpen });
    });

    onBtn.addEventListener("click", () => {
        if (powered) return;
        powered = true;
        applyState();
        nuiSend({ type: "power", on: true });
    });

    offBtn.addEventListener("click", () => {
        if (!powered) return;
        powered = false;
        applyState();
        nuiSend({ type: "power", on: false });
    });

    modeCold.addEventListener("click", () => {
        mode = mode === "cold" ? null : "cold";
        applyState();
        nuiSend({ type: "mode", mode });
    });

    modeWarm.addEventListener("click", () => {
        mode = mode === "warm" ? null : "warm";
        applyState();
        nuiSend({ type: "mode", mode });
    });

    document.getElementById("panel").addEventListener(
        "wheel",
        (e) => {
            if (!powered || (keepStable && keepStable.checked)) return;
            e.preventDefault();
            const delta = Math.sign(e.deltaY) * -0.2;
            temp = Math.max(10, Math.min(35, temp + delta));
            applyState();
            nuiSend({ type: "temp", value: Number(temp.toFixed(1)) });
        },
        { passive: false }
    );

    // ...existing code...
    window.addEventListener("message", (e) => {
        const data = e.data || {};

        if (typeof data.openDoorsText === "string") openDoorsLabel = data.openDoorsText;
        if (typeof data.closeDoorsText === "string") closeDoorsLabel = data.closeDoorsText;

        if (data.action === "helper") {
            if (data.show) {
                menuHelper.classList.remove("hidden");
                menuHelper.textContent = "Premi O per aprire il menu";
            } else {
                menuHelper.classList.add("hidden");
            }
        }

        if (data.action === "show") {
            root.classList.remove("hidden");
            menuHelper.textContent = "Premi O per interagire/non interagire con il menu";
            menuHelper.classList.remove("hidden");
        }
        if (data.action === "hide") {
            root.classList.add("hidden");
            menuHelper.classList.add("hidden");
        }
        if (data.type === "hideRouteUI") {
            root.classList.add("hidden");
            menuHelper.classList.add("hidden");
        }
        if (data.action === "set") {
            if (typeof data.powered === "boolean") powered = data.powered;
            if (typeof data.doorsOpen === "boolean") doorsOpen = data.doorsOpen;
            if (typeof data.mode === "string" || data.mode === null) mode = data.mode;
            if (typeof data.temp === "number") temp = data.temp;
            applyState();
        }
    });

    // Initial paint
    applyState();

    // Start hidden for NUI (Lua should send {action:'show'})
    // root.classList.add('hidden');

    // Da rimuovere
    //  document.addEventListener("keydown", (e) => {
    //  if (e.key.toLowerCase() === "m") {
    //      menuHelper.textContent = "Premi ESC per chiudere il menu";
    //  } else if (e.key === "Escape") {
    //      menuHelper.textContent = "Premi M per aprire il menu";
    //  }
    //  });

})();