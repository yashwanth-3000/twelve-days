"use client";
// The hero's background: the ruled sheet's dot grid, with patches of dots that drift and breathe like snow
// settling, a few in pine, and a soft lamp that follows the pointer. Drawn on a canvas at up to 30 frames a
// second, only while it is on screen and the tab is visible; one still frame when the reader asks for less motion.
import { useEffect, useRef } from "react";

const SPACING = 14, DOT = 2, BASE = 0.07, PATTERN = 220, COVERAGE = 0.55, SOFT = 0.12, DENSITY = 0.32, ACCENT = 0.22, LAMP = 150;

function hash(x: number, y: number) {
  const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453;
  return s - Math.floor(s);
}
function noise(x: number, y: number) {
  const xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi;
  const u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf);
  const a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}
const smooth = (e0: number, e1: number, x: number) => { const t = Math.min(1, Math.max(0, (x - e0) / (e1 - e0))); return t * t * (3 - 2 * t); };

export default function HeroField() {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const canvas = ref.current!;
    const ctx = canvas.getContext("2d")!;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let w = 0, h = 0, cols = 0, rows = 0, raf = 0, last = 0, visible = true;
    let cells: { r: number; a: number; phase: number; hold: number }[] = [];
    const mouse = { x: -9999, y: -9999, k: 0, tk: 0 };

    function size() {
      const dpr = Math.min(2, window.devicePixelRatio || 1), r = canvas.getBoundingClientRect();
      w = r.width; h = r.height;
      canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      cols = Math.ceil(w / SPACING); rows = Math.ceil(h / SPACING);
      cells = [];
      for (let j = 0; j < rows; j++) for (let i = 0; i < cols; i++) {
        cells.push({ r: hash(i * 1.7, j * 2.3), a: hash(i * 3.1, j * 0.7), phase: hash(i, j) * Math.PI * 2, hold: 0.5 + hash(j, i) * 3.5 });
      }
    }

    function draw(t: number) {
      ctx.clearRect(0, 0, w, h);
      mouse.k += (mouse.tk - mouse.k) * 0.12;
      const drift = t * 0.00004;
      for (let j = 0; j < rows; j++) {
        for (let i = 0; i < cols; i++) {
          const c = cells[j * cols + i], x = i * SPACING + (SPACING - DOT) / 2, y = j * SPACING + (SPACING - DOT) / 2;
          // Fade the field out towards the middle, where the headline sits, and towards the edges.
          const cx = (x / w - 0.5) * 2, cy = (y / h - 0.45) * 2;
          const centre = smooth(0.25, 0.85, Math.sqrt(cx * cx * 0.9 + cy * cy * 1.4));
          const n = noise(x / PATTERN + drift, y / PATTERN - drift * 0.6);
          const lit = c.r < DENSITY ? smooth(1 - COVERAGE - SOFT, 1 - COVERAGE + SOFT, n) : 0;
          const breathe = 0.5 + 0.5 * Math.sin(t * 0.001 / c.hold + c.phase);
          const dx = x - mouse.x, dy = y - mouse.y, lamp = mouse.k * Math.max(0, 1 - Math.sqrt(dx * dx + dy * dy) / LAMP);
          const alpha = BASE + (lit * breathe * 0.42 + lamp * 0.35) * (0.35 + 0.65 * centre);
          ctx.fillStyle = lit > 0.4 && c.a < ACCENT ? `rgba(29,107,64,${Math.min(0.9, alpha * 1.6)})` : `rgba(10,10,10,${alpha})`;
          ctx.fillRect(x, y, DOT, DOT);
        }
      }
    }

    function loop(t: number) {
      raf = requestAnimationFrame(loop);
      if (!visible || document.hidden || t - last < 33) return;
      last = t;
      draw(t);
    }

    size();
    draw(performance.now());
    const ro = new ResizeObserver(() => { size(); draw(performance.now()); });
    ro.observe(canvas);
    const io = new IntersectionObserver(([e]) => { visible = e.isIntersecting; });
    io.observe(canvas);
    const onMove = (e: PointerEvent) => { const r = canvas.getBoundingClientRect(); mouse.x = e.clientX - r.left; mouse.y = e.clientY - r.top; mouse.tk = 1; };
    const onLeave = () => { mouse.tk = 0; };
    const host = canvas.parentElement!;
    if (!reduce) {
      raf = requestAnimationFrame(loop);
      host.addEventListener("pointermove", onMove);
      host.addEventListener("pointerleave", onLeave);
    }
    return () => { cancelAnimationFrame(raf); ro.disconnect(); io.disconnect(); host.removeEventListener("pointermove", onMove); host.removeEventListener("pointerleave", onLeave); };
  }, []);
  return <canvas ref={ref} className="hero-field" aria-hidden="true" />;
}
