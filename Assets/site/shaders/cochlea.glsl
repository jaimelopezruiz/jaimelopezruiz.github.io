precision highp float;
uniform float uRaw;
uniform vec2 uRes;
uniform float uT;
uniform vec2 uM;
uniform float uFog;
uniform float uShot;
uniform float uShift;
uniform float uIns;

const float PHIMAX = 15.708; /* 2.5 turns (900 deg) */
const float B = 0.082;
const float R0 = 3.45;
const float H = 0.31;

float sdBox(vec3 p, vec3 b) {
  vec3 q = abs(p) - b;
  return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float smin(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

float INS;
float WALL_GLOW;

/* Brutalist-anatomical cutaway of the 2.5-turn cochlear canal (scala tympani)
   with tangential entry cannula, flexible silicone carrier, and 8 bipolar contacts. */
vec2 map(vec3 p) {
  float r = length(p.xz);
  float a = atan(p.z, p.x);
  if (a < 0.0) a += 6.2831853;

  /* 1. Central modiolus bone core + architectural specimen datum slab */
  float hNorm = clamp((p.y + 0.8) / 5.6, 0.0, 1.0);
  float modRad = mix(1.55, 0.34, pow(hNorm, 0.78));
  float flute = 0.025 * cos(a * 12.0) * (1.0 - hNorm * 0.6);
  float dMod = max(r - modRad - flute, max(-0.95 - p.y, p.y - 4.85));

  float dOuter = 1e3;
  float dVoid = 1e3;
  float dSilicone = 1e3;
  float dContacts = 1e3;
  float glow = 0.0;

  /* 2. 2.5-turn spiral bony shell + hollow scala tympani lumen + 90-deg section cutaway */
  for (int k = 0; k < 3; k++) {
    float phi = a + 6.2831853 * float(k);
    if (phi <= PHIMAX + 0.18) {
      float phc = min(phi, PHIMAX);
      float e = exp(-B * phc);
      float Rc = R0 * e;
      float Yc = H * phc;
      vec2 q = vec2(r - Rc, p.y - Yc);

      /* Slightly ovoid anatomical canal lumen and thick sectioned bone wall */
      vec2 qScale = vec2(q.x, q.y * 1.12);
      float rin = 0.35 * e + 0.115;
      float wall = 0.21 * e + 0.085;
      float rout = rin + wall;

      float shell = length(qScale) - rout;
      if (phi > PHIMAX) {
        shell = max(shell, (phi - PHIMAX) * Rc - 0.12);
      }
      dOuter = smin(dOuter, shell, 0.34 * e + 0.08);

      /* Hollow lumen + architectural upper-outer cutaway window exposing the canal interior */
      if (phi <= PHIMAX) {
        float lumen = length(qScale) - rin;
        float notch = max(max(-q.x - rin * 0.22, -q.y - rin * 0.04), length(qScale) - (rout + 0.25));
        dVoid = min(dVoid, min(lumen, notch));
      }

      /* Flexible electrode array inside the hollow canal */
      if (phi <= INS && phi <= PHIMAX) {
        float proxWave = sin(phi * 1.15 - 0.35);
        float latOff = rin * (0.14 + 0.34 * proxWave);
        vec2 qa = q - vec2(latOff, -rin * 0.16);
        float rSil = 0.058 * (0.55 + 0.45 * e);
        float dArr = length(qa) - rSil;

        /* Smooth rounded apical tip */
        float sTip = INS - phi;
        if (sTip < 0.08) {
          dArr = max(dArr, -sTip * Rc);
        }
        dSilicone = min(dSilicone, dArr);

        /* 8 discrete platinum/amber electrode contacts (E1..E8) near the distal tip */
        float cSpan = 0.36;
        if (sTip > 0.06 && sTip < 0.06 + 8.0 * cSpan) {
          float u = (sTip - 0.06) / cSpan;
          float band = abs(fract(u) - 0.5);
          if (band < 0.21) {
            dContacts = min(dContacts, length(qa) - rSil * 1.34);
          }
          /* Bipolar wall-proximity field pulse on nearby canal wall */
          float wallProx = smoothstep(0.05, 0.42, abs(proxWave));
          float pulse = 0.65 + 0.35 * sin(uT * 4.2 - floor(u * 0.5) * 1.7);
          float dWallDist = length(q - vec2(latOff, -rin * 0.16));
          glow = max(glow, wallProx * pulse * exp(-dWallDist * dWallDist * 14.0));
        }
      }
    }
  }

  /* Combine bone shell + modiolus + machined temporal-bone specimen base */
  float dBone = smin(dOuter, dMod, 0.38);
  float dSlab = sdBox(p - vec3(0.0, -1.28, 0.0), vec3(4.55, 0.34, 4.55)) - 0.03;
  float slabCut = sdBox(p - vec3(2.8, -0.5, 2.8), vec3(2.2, 2.5, 2.2));
  dSlab = max(dSlab, -slabCut * 0.0); /* clean square specimen plinth */
  dBone = min(dBone, dSlab);

  /* Carve out the hollow scala tympani canal and basal round-window entry port */
  vec2 qEntry = vec2(p.x - R0, p.y - (H / R0) * max(p.z, -0.45));
  float entryBore = max(length(qEntry) - 0.44, max(-0.45 - p.z, p.z - 0.25));
  dBone = max(dBone, -min(dVoid, entryBore));

  /* 3. Tangential robotic insertion guide cannula feeding into phi = 0 */
  float zLead = p.z;
  vec2 qLead = vec2(p.x - (R0 - B * zLead * 0.18), p.y - (H / R0) * zLead);
  float radLead = length(qLead);
  float dCannula = max(abs(radLead - 0.22) - 0.042, max(-3.3 - zLead, zLead + 0.32));

  /* Lead-in portion of the flexible silicone carrier emerging from the cannula */
  if (zLead < 0.05 && zLead > -3.4) {
    float leadSil = max(radLead - 0.062, max(-3.35 - zLead, zLead - 0.04));
    dSilicone = min(dSilicone, leadSil);
    /* Contacts still inside/emerging from entry when INS is small */
    if (zLead > -0.32) {
      float sPre = INS - (zLead / R0);
      float cSpan = 0.36;
      if (sPre > 0.06 && sPre < 0.06 + 8.0 * cSpan) {
        float band = abs(fract((sPre - 0.06) / cSpan) - 0.5);
        if (band < 0.21) dContacts = min(dContacts, radLead - 0.082);
      }
    }
  }

  /* Ground datum plane */
  float dGround = p.y + 1.65;

  WALL_GLOW = glow;

  vec2 res = vec2(dBone, 1.0);
  if (dCannula < res.x) res = vec2(dCannula, 2.0);
  if (dGround < res.x) res = vec2(dGround, 4.0);
  if (dSilicone < res.x) res = vec2(dSilicone, 6.0);
  if (dContacts < res.x) res = vec2(dContacts, 5.0);
  return res;
}

vec3 nrm(vec3 p) {
  vec2 e = vec2(0.0025, 0.0);
  return normalize(vec3(
    map(p + e.xyy).x - map(p - e.xyy).x,
    map(p + e.yxy).x - map(p - e.yxy).x,
    map(p + e.yyx).x - map(p - e.yyx).x
  ));
}

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float bayer2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }

void main() {
  vec2 uv = (gl_FragCoord.xy - 0.5 * uRes) / uRes.y;
  uv.x += uShift;

  INS = uIns >= 0.0 ? uIns : (0.5 + 0.5 * sin(uT * 0.22 - 1.2)) * 9.42;

  /* Cursor orbits/tilts inspection angle rather than plunging scene into a spotlight */
  float mAz = (uM.x - 0.5) * 1.05;
  float mEl = (uM.y - 0.5) * 0.45;
  float ang = 0.62 + uT * 0.032 + mAz;

  vec3 ro;
  vec3 ta;
  float fl;
  if (uShot > 1.5) {
    /* High axial plan-oblique view: clearly shows angular insertion depth around 2.5 turns */
    ro = vec3(9.8 * sin(ang + 0.4), 11.8 + mEl * 2.4, 9.8 * cos(ang + 0.4));
    ta = vec3(0.0, 1.45, 0.0);
    fl = 1.65;
  } else {
    /* Primary 3/4 brutalist-anatomical section elevation showing entry cannula & lumen */
    ro = vec3(12.2 * sin(ang), 6.8 + mEl * 3.2, 12.2 * cos(ang));
    ta = vec3(0.0, 1.35, 0.0);
    fl = 1.48;
  }

  vec3 ww = normalize(ta - ro);
  vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
  vec3 vv = cross(uu, ww);
  vec3 rd = normalize(uv.x * uu + uv.y * vv + fl * ww);

  float t = 0.0;
  vec2 h = vec2(0.0);
  bool hit = false;
  for (int i = 0; i < 140; i++) {
    h = map(ro + rd * t);
    if (h.x < 0.0018 * t) { hit = true; break; }
    t += h.x * 0.62;
    if (t > 46.0) break;
  }

  float L = 0.045 + 0.14 * exp(-abs(rd.y + 0.08) * 5.0) * uFog;
  float acc = 0.0;

  if (hit) {
    vec3 p = ro + rd * t;
    vec3 n = nrm(p);
    map(p);
    float wGlow = WALL_GLOW;

    /* Crisp architectural studio key + fill + rim lighting so the canal interior is always legible */
    vec3 keyDir = normalize(vec3(0.55, 0.78, 0.30));
    vec3 fillDir = normalize(-ro);
    vec3 rimDir = normalize(vec3(-0.6, 0.55, -0.58));

    float dif = max(dot(n, keyDir), 0.0);
    float fill = max(dot(n, fillDir), 0.0) * 0.32;
    float rim = pow(max(dot(n, rimDir), 0.0), 2.2) * 0.34;
    float occ = clamp(map(p + n * 0.22).x / 0.22, 0.0, 1.0);
    float sh = clamp(map(p + keyDir * 0.35).x / 0.35, 0.15, 1.0);

    float base = 0.44;
    if (h.y == 4.0) base = 0.09;       /* dark datum floor */
    else if (h.y == 2.0) base = 0.58;  /* machined metallic guide cannula */
    else if (h.y == 6.0) base = 0.78;  /* pale silicone electrode carrier */

    L = base * (0.28 + 0.72 * occ) * (0.32 + 0.95 * dif * sh + fill) + rim * occ;

    /* Subtle machined section-plane contour lines & 45-deg angular station ticks on bone */
    if (h.y == 1.0) {
      /* Highlight flat architectural section-cut faces so the cutaway reads like a technical drawing */
      float secFace = smoothstep(0.88, 0.98, abs(n.y));
      float hatch = step(0.55, fract((p.x + p.z) * 5.5));
      L += secFace * (0.08 + 0.07 * hatch) * step(-0.6, p.y);

      /* Subtle 45-degree radial datum lines on the specimen base */
      if (p.y < -0.92 && p.y > -1.0) {
        float ang8 = abs(fract(atan(p.z, p.x) * 8.0 / 6.2831853) - 0.5);
        if (ang8 < 0.018 && length(p.xz) > 1.6) L += 0.22;
      }

      /* Bipolar impedance wall-proximity glow reflected on the inner scala tympani wall */
      if (wGlow > 0.14 && p.y > -0.6) {
        acc = clamp((wGlow - 0.14) * 1.35, 0.0, 0.85);
      }
    }

    /* Ground grid rule lines */
    if (h.y == 4.0) {
      vec2 gf = abs(fract(p.xz * 0.5) - 0.5);
      float gln = 1.0 - smoothstep(0.0, 0.025, min(gf.x, gf.y));
      L += gln * 0.07 * exp(-length(p.xz) * 0.09);
    }

    /* Discrete platinum/amber electrode contacts E1..E8 */
    if (h.y == 5.0) {
      acc = 1.0;
      L = 0.85;
    }

    float fogk = 1.0 - exp(-t * 0.022 * uFog);
    L = mix(L, 0.11, fogk);
  }

  L = pow(clamp(L, 0.0, 1.0), 0.84);
  L += (hash(gl_FragCoord.xy * 1.7) - 0.5) * 0.045;

  float v = clamp(L, 0.0, 1.0) * 3.0;
  float b = floor(v);
  float lev = min(3.0, b + step(bayer4(gl_FragCoord.xy), v - b));

  vec3 c0 = vec3(0.039, 0.039, 0.043);
  vec3 c1 = vec3(0.17, 0.165, 0.155);
  vec3 c2 = vec3(0.46, 0.44, 0.41);
  vec3 c3 = vec3(0.89, 0.87, 0.82);

  vec3 col = lev < 0.5 ? c0 : (lev < 1.5 ? c1 : (lev < 2.5 ? c2 : c3));
  if (uRaw > 0.5) col = mix(c0, c3, clamp(L, 0.0, 1.0));

  if (acc > 0.08) {
    float thr = bayer4(gl_FragCoord.xy);
    if (acc > 0.92) {
      col = (uRaw > 0.5 || thr < 0.88) ? vec3(0.92, 0.64, 0.23) : vec3(0.52, 0.33, 0.09);
    } else if (uRaw > 0.5) {
      col = mix(col, vec3(0.91, 0.63, 0.23), acc * 0.75);
    } else if (thr < acc * 0.85) {
      col = vec3(0.91, 0.63, 0.23);
    }
  }

  gl_FragColor = vec4(col, 1.0);
}
