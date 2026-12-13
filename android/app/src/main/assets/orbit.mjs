// Project a twisted tube onto the hero. Cache a single high-DPI rendering for tab changes.
let cached;
export function paintOrbit(canvas) {
  if (!canvas) return;
  const ctx = canvas.getContext('2d');
  if (cached) { ctx.drawImage(cached,0,0); return; }
  const {sin,cos,PI} = Math;
  ctx.save();
  ctx.translate(360,360);
  ctx.scale(3.3,3.3);
  ctx.rotate(-0.68);
  const rings = [];
  const stops = [[188,152,255],[121,193,255],[92,255,207],[206,254,195],[83,218,205],[188,152,255]];
  function shade(phase) {
    let f = ((phase % 1 + 1) % 1) * (stops.length-1);
    const i = Math.floor(f);
    return stops[i].map((v,k) => Math.round(v + (stops[i+1][k]-v)*(f-i))).join(',');
  }
  for (let i=0; i<172; i++) {
    const u = i * 2 * PI/172;
    const points = [];
    const r = 61 + 5*cos(3*u-0.4);
    for (let j=0; j<=80; j++) {
      const v = j * 2*PI/80;
      const radius = 24 + 6*sin(3*u + 2*v) + 4*cos(2*u);
      const x = (r+radius*cos(v))*cos(u) + 7*sin(v+u);
      const y = (r+radius*cos(v))*sin(u)*0.78 + radius*sin(v)*0.87 + 7*sin(3*u);
      points.push([x,y]);
    }
    rings.push({points,phase:i/172,z:sin(u)+0.3*cos(2*u)});
  }
  for (const {points,phase,z} of [...rings].sort((a,b)=>a.z-b.z)) {
    ctx.beginPath();
    for (const [x,y] of points) ctx.lineTo(x,y);
    ctx.closePath();
    ctx.fillStyle = 'rgba(4,34,44,0.048)';
    ctx.fill();
    ctx.lineWidth = 0.68;
    ctx.strokeStyle = `rgba(${shade(phase)},${0.68 + 0.24*z})`;
    ctx.stroke();
  }
  ctx.globalCompositeOperation = 'screen';
  for (let i=0;i<rings.length;i++) {
    const a = rings[i], b = rings[(i+1)%rings.length];
    for (let j=0;j<80;j++) {
      const glint = Math.pow(Math.max(0,cos(j/80*PI*4+a.phase*PI*6)),6);
      ctx.beginPath();
      ctx.moveTo(...a.points[j]); ctx.lineTo(...b.points[j]);
      ctx.lineWidth = 0.48 + 0.52*glint;
      ctx.strokeStyle = `rgba(${shade(a.phase-j/500)},${0.11+glint*0.48})`;
      ctx.stroke();
    }
  }
  ctx.restore();
  cached = canvas;
}
