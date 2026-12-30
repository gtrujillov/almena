// The scene of the app, for the web: grains of light with their own physics, moved by the graphics chip.
(() => {
  const LIFT = 0.36, WALL = "M15 89a7 7 0 0 1-7-7V18.5a3.5 3.5 0 0 1 3.5-3.5h13a3.5 3.5 0 0 1 3.5 3.5v10a3.5 3.5 0 0 0 3.5 3.5h5a3.5 3.5 0 0 0 3.5-3.5v-10a3.5 3.5 0 0 1 3.5-3.5h13a3.5 3.5 0 0 1 3.5 3.5v10a3.5 3.5 0 0 0 3.5 3.5h5a3.5 3.5 0 0 0 3.5-3.5v-10a3.5 3.5 0 0 1 3.5-3.5h13a3.5 3.5 0 0 1 3.5 3.5V82a7 7 0 0 1-7 7Z";
  const noise = `
    float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
      return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }`;
  const move = `#version 300 es
    precision highp float;
    in vec4 place, speed, goal; out vec4 nextPlace, nextSpeed;
    uniform vec4 clock, pointer, shock;
    ${noise}
    void main() {
      vec3 p = place.xyz, v = speed.xyz; float seed = place.w, time = clock.x, dt = clock.y;
      vec2 field = vec2(noise(p.xy * 1.7 + time * .13 + seed), noise(p.yx * 1.7 - time * .11 + seed * 7.)) - .5;
      if (goal.w > 1.5) {
        v.xy += (field * .35 - v.xy * .9) * dt; v.z -= v.z * .9 * dt;
        float wide = clock.z * 1.25;
        if (abs(p.x) > wide) p.x = -sign(p.x) * wide * .99;
        if (abs(p.y) > 1.25) p.y = -sign(p.y) * 1.24;
      } else {
        float awake = smoothstep(seed * .55, seed * .55 + .5, pointer.w);
        vec3 way = goal.xyz + vec3(field * .006, 0) - p;
        v += way * mix(1.5, 34., awake) * dt;
        v.xy += vec2(-way.y, way.x) * 7. * awake * dt;
        v *= exp(-mix(2., 7.4, awake) * dt);
      }
      vec2 away = p.xy - pointer.xy;
      v.xy += normalize(away + 1e-4) * pointer.z * exp(-dot(away, away) * 42.) * dt;
      vec2 from = p.xy - shock.xy; float reach = length(from), gap = (reach - shock.z * 2.6) * 9.;
      float hit = exp(-gap * gap) * shock.w * exp(-shock.z * 1.6);
      v.xy += from / max(reach, .02) * hit * (.4 + seed) * dt; v.z += (seed - .5) * hit * dt;
      nextPlace = vec4(p + v * dt, seed);
      nextSpeed = vec4(v, mix(speed.w, goal.w > .5 && goal.w < 1.5 ? 1. : 0., 1. - exp(-6. * dt)));
      gl_Position = vec4(0);
    }`;
  const spark = `#version 300 es
    precision highp float;
    in vec4 place, speed, goal; out vec3 color;
    uniform vec4 clock, pointer, light, view;
    void main() {
      float yaw = pointer.x * .13, pitch = -pointer.y * .09, seed = place.w, warm = speed.w;
      vec3 p = place.xyz; bool dust = goal.w > 1.5;
      p = vec3(p.x * cos(yaw) + p.z * sin(yaw), p.y, p.z * cos(yaw) - p.x * sin(yaw));
      p = vec3(p.x, p.y * cos(pitch) - p.z * sin(pitch), p.z * cos(pitch) + p.y * sin(pitch));
      float depth = 1. / max(.25, 1. - p.z * .55); vec2 at = p.xy * depth;
      if (!dust) at = vec2(0, ${LIFT}) + (at - vec2(0, ${LIFT})) * view.x;
      float twinkle = .72 + .28 * sin(clock.x * (1. + seed * 3.) + seed * 90.);
      vec3 calm = vec3(.40, .57, 1.);
      color = calm * (.32 + .46 * seed * seed + .4 * min(1., length(speed.xyz) * .5));
      color = mix(color, vec3(1., .62, .2) * mix(.2, 1., light.z), warm) * twinkle;
      if (dust) color = calm * (.1 + .45 * pow(seed, 5.)) * twinkle;
      gl_Position = vec4(at.x / clock.z, at.y, 0, 1);
      gl_PointSize = max(1.6, clock.w / 760. * (1.6 + 2.2 * seed * seed + (dust ? 2.4 * pow(seed, 8.) : 0.)) * depth * (1. + warm * .35) * view.y);
    }`;
  const glow = `#version 300 es
    precision mediump float; in vec3 color; out vec4 paint;
    void main() { vec2 p = gl_PointCoord * 2. - 1.; float r = dot(p, p); paint = vec4(color * exp(-r * 3.) * smoothstep(1., .75, r), 0); }`;
  const quad = `#version 300 es
    out vec2 at; void main() { at = vec2(gl_VertexID == 1 ? 3 : -1, gl_VertexID == 2 ? 3 : -1); gl_Position = vec4(at, 0, 1); }`;
  const night = `#version 300 es
    precision highp float; in vec2 at; out vec4 paint;
    uniform vec4 clock, light, view, shock;
    ${noise}
    float clouds(vec2 p) { float sum = 0., size = .5; for (int i = 0; i < 4; i++) { sum += size * noise(p); p = p * 2.03 + 17.1; size *= .5; } return sum; }
    void main() {
      vec2 p = vec2(at.x * clock.z, at.y), center = vec2(0, ${LIFT}), q = center + (p - center) / view.x; float time = clock.x, dawn = light.w;
      vec3 color = mix(vec3(.0012, .0018, .0033), vec3(.0036, .0058, .013), smoothstep(1.2, -1.1, at.y));
      float mist = clouds(p * 1.25 + vec2(time * .018, -time * .01) + clouds(p * .8 - time * .012));
      color += vec3(.24, .42, 1.) * pow(mist, 3.) * .05;
      float far = length((q - light.xy) * vec2(.8, 1.));
      color += vec3(1., .4, .08) * light.z * (.16 * exp(-far * 3.4) + .035 * exp(-far * 1.1)) * (.45 + mist);
      float low = at.y + .25 * mist;
      color += mix(vec3(.95, .36, .1), vec3(.1, .17, .42), smoothstep(-1.1, .5, low)) * dawn * (.05 + .55 * exp(-(low + 1.05) * 2.1));
      float ring = length(q - shock.xy) - shock.z * 2.6;
      color += vec3(.24, .42, 1.) * shock.w * .006 * exp(-ring * ring * 170.) * exp(-shock.z * 2.4);
      color = pow(max(color, 0.), vec3(.4545));
      // Joins the color of the page at the bottom.
      color = mix(vec3(.0314, .0431, .0706), color, max(dawn, smoothstep(-1., -.55, at.y)));
      paint = vec4(color + (hash(gl_FragCoord.xy + fract(time) * 61.) - .5) * .012, 1);
    }`;

  // What the grains draw is painted once in a small canvas, and its pixels become places.
  function points(shape, lights) {
    const wide = 800, high = 400, canvas = document.createElement("canvas");
    canvas.width = wide; canvas.height = high;
    const paint = canvas.getContext("2d", { willReadFrequently: true });
    paint.fillStyle = paint.strokeStyle = "#fff";
    if (shape === "mark") {
      paint.translate(wide / 2, high / 2);
      paint.scale(2.08, 2.08);
      paint.translate(-50, -52);
      if (!lights) {
        paint.fill(new Path2D(WALL));
        paint.globalCompositeOperation = "destination-out";
        paint.lineWidth = 9; paint.lineCap = paint.lineJoin = "round";
        paint.stroke(new Path2D("M27 47 41 60 27 73"));
      }
      paint.beginPath(); paint.roundRect(51, 66, 25, 11, 4); paint.fill();
    } else if (!lights) {
      paint.fillRect(0, 352, wide, 48);
      for (let x = -7; x <= 7; x++) paint.fillRect(383 + x * 58, 318, 34, 36);
    }
    const data = paint.getImageData(0, 0, wide, high).data, found = [], lift = shape === "mark" ? LIFT : 0;
    for (let i = 0; i < wide * high; i++) if (data[i * 4 + 3] > 127) found.push([(i % wide + 0.5) / 200 - 2, 1 - (Math.floor(i / wide) + 0.5) / 200 + lift]);
    return found;
  }
  function goals(shape, count) {
    const wall = shape === "dust" ? [] : points(shape, false), lights = shape === "mark" ? points(shape, true) : [], all = new Float32Array(count * 4);
    for (let i = 0; i < count; i++) {
      const share = i % 100 / 100, deep = Math.random() - 0.5, kind = wall.length && share < 0.84 ? lights.length && share < 0.05 ? 1 : 0 : 2, list = kind === 1 ? lights : wall;
      const [x, y] = kind === 2 ? [Math.random() * 4 - 2, Math.random() * 2.4 - 1.2] : list[Math.floor(Math.random() * list.length)];
      all.set([x + (Math.random() - 0.5) * 0.005, y + (Math.random() - 0.5) * 0.005, deep * (kind === 2 ? 1.6 : kind ? 0.05 : 0.16), kind], i * 4);
    }
    return all;
  }

  window.almenaScene = (canvas, shape, { dawn = 0, lit = 0, wait = 900 } = {}) => {
    const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const gl = canvas.getContext("webgl2", { alpha: false, antialias: false, powerPreference: "high-performance", preserveDrawingBuffer: still });
    if (!gl) return canvas.classList.add("plain");
    const count = innerWidth < 700 || (navigator.hardwareConcurrency || 8) < 6 ? 16000 : 52000;
    function program(vertex, fragment, outputs) {
      const made = gl.createProgram();
      for (const [kind, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
        const shader = gl.createShader(kind);
        gl.shaderSource(shader, source); gl.compileShader(shader); gl.attachShader(made, shader);
      }
      ["place", "speed", "goal"].forEach((name, index) => gl.bindAttribLocation(made, index, name));
      if (outputs) gl.transformFeedbackVaryings(made, outputs, gl.INTERLEAVED_ATTRIBS);
      gl.linkProgram(made);
      if (!gl.getProgramParameter(made, gl.LINK_STATUS)) return null;
      return { made, at: name => gl.getUniformLocation(made, name) };
    }
    const mover = program(move, `#version 300 es\nprecision lowp float; out vec4 c; void main() { c = vec4(0); }`, ["nextPlace", "nextSpeed"]);
    const sparks = program(spark, glow), sky = program(quad, night);
    if (!mover || !sparks || !sky) return canvas.classList.add("plain");
    const first = new Float32Array(count * 8);
    for (let i = 0; i < count; i++) first.set([Math.random() * 4 - 2, Math.random() * 2.4 - 1.2, Math.random() * 1.6 - 0.8, Math.random(), 0, 0, 0, 0], i * 8);
    const grains = [0, 1].map(() => { const made = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, made); gl.bufferData(gl.ARRAY_BUFFER, first, gl.DYNAMIC_COPY); return made; });
    const target = gl.createBuffer(), empty = gl.createVertexArray();
    const fill = data => { gl.bindBuffer(gl.ARRAY_BUFFER, target); gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW); };
    fill(goals("dust", count));
    const layouts = grains.map(buffer => {
      const layout = gl.createVertexArray();
      gl.bindVertexArray(layout); gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
      [0, 1].forEach(index => { gl.enableVertexAttribArray(index); gl.vertexAttribPointer(index, 4, gl.FLOAT, false, 32, index * 16); });
      gl.bindBuffer(gl.ARRAY_BUFFER, target); gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 4, gl.FLOAT, false, 0, 0);
      return layout;
    });
    gl.bindVertexArray(null); gl.bindBuffer(gl.ARRAY_BUFFER, null);
    const feedback = gl.createTransformFeedback();
    const frame = { clock: [0, 1 / 60, 1, 1], pointer: [0, 0, 0, 0], shock: [0, LIFT, 10, 0], light: [0.281, 0.157, 0, 0], view: [1, 1, 0, 0] };
    let now = 0, mouse = [0, 0], inside = false, visible = false, last = 0, formed = false, asked = 0;

    function size() {
      const scale = Math.min(devicePixelRatio || 1, 2), wide = Math.round(canvas.clientWidth * scale), high = Math.round(canvas.clientHeight * scale);
      if (canvas.width !== wide || canvas.height !== high) { canvas.width = wide; canvas.height = high; }
      frame.clock[2] = wide / Math.max(1, high); frame.clock[3] = high;
      // Narrow windows see the same shape, smaller.
      frame.view[0] = shape === "mark" ? Math.min(1, frame.clock[2] / 0.98) : 1;
      frame.view[1] = canvas.width < 900 ? 1.15 : 1;
    }
    function send(program, ...names) { names.forEach(name => gl.uniform4fv(program.at(name), frame[name])); }
    function step(dt) {
      frame.clock[0] += dt; frame.clock[1] = dt; frame.pointer[3] += dt; frame.shock[2] += dt;
      const soft = 1 - Math.exp(-5 * dt), hurry = Math.min(1, Math.hypot(mouse[0] - frame.pointer[0], mouse[1] - frame.pointer[1]) * 5);
      frame.pointer[0] += (mouse[0] - frame.pointer[0]) * soft;
      frame.pointer[1] += (mouse[1] - frame.pointer[1]) * soft;
      frame.pointer[2] += ((inside ? hurry * 34 : 0) - frame.pointer[2]) * soft;
      if (formed) { frame.light[2] += (lit - frame.light[2]) * soft; frame.light[3] += (dawn - frame.light[3]) * (1 - Math.exp(-1.6 * dt)); }
      gl.useProgram(mover.made); send(mover, "clock", "pointer", "shock");
      gl.bindVertexArray(layouts[now]); gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, feedback);
      gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, grains[1 - now]);
      gl.enable(gl.RASTERIZER_DISCARD); gl.beginTransformFeedback(gl.POINTS); gl.drawArrays(gl.POINTS, 0, count); gl.endTransformFeedback(); gl.disable(gl.RASTERIZER_DISCARD);
      gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, null); gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null);
      now = 1 - now;
    }
    function draw() {
      gl.viewport(0, 0, canvas.width, canvas.height); gl.disable(gl.BLEND);
      gl.useProgram(sky.made); send(sky, "clock", "light", "view", "shock"); gl.bindVertexArray(empty); gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
      gl.useProgram(sparks.made); send(sparks, "clock", "pointer", "light", "view"); gl.bindVertexArray(layouts[now]); gl.drawArrays(gl.POINTS, 0, count);
      gl.bindVertexArray(null);
    }
    function form() { if (formed) return; formed = true; frame.pointer[3] = 0; fill(goals(shape, count)); }
    function tick(time) {
      asked = 0;
      if (!visible || document.hidden) { last = 0; return; }
      const passed = last ? Math.min(0.05, (time - last) / 1000) : 1 / 60;
      last = time;
      if (frame.clock[0] * 1000 > wait) form();
      // Two short steps, so that slow screens move the same.
      for (let i = 0, parts = passed > 0.012 ? 2 : 1; i < parts; i++) step(passed / parts);
      draw();
      ask();
    }
    function ask() { if (!asked && visible) asked = requestAnimationFrame(tick); }
    size();
    if (still) {
      // One image, already formed.
      const picture = () => { size(); draw(); };
      form();
      for (let i = 0; i < 260; i++) step(1 / 60);
      picture();
      return addEventListener("resize", picture);
    }
    const spot = event => {
      const box = canvas.getBoundingClientRect(), x = (event.clientX - box.left) / box.width * 2 - 1, y = 1 - (event.clientY - box.top) / box.height * 2;
      return [x * frame.clock[2] / frame.view[0], LIFT + (y - LIFT) / frame.view[0]];
    };
    canvas.parentElement.addEventListener("pointermove", event => { mouse = spot(event); inside = true; });
    canvas.parentElement.addEventListener("pointerleave", () => { inside = false; });
    canvas.parentElement.addEventListener("click", event => { if (!event.target.closest("a, button, details")) { const [x, y] = spot(event); frame.shock = [x, y, 0, 38]; } });
    addEventListener("resize", size);
    document.addEventListener("visibilitychange", ask);
    // The browser may take the graphics back: the page still works without the scene.
    canvas.addEventListener("webglcontextlost", () => { visible = false; canvas.classList.add("plain"); });
    new IntersectionObserver(entries => { visible = entries[0].isIntersecting; ask(); }).observe(canvas);
  };
})();
