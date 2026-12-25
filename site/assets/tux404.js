import * as THREE from 'three';
import { GLTFLoader } from './vendor/three/loaders/GLTFLoader.js';
import { RoundedBoxGeometry } from './vendor/three/geometries/RoundedBoxGeometry.js';
import { RoomEnvironment } from './vendor/three/environments/RoomEnvironment.js';

const container = document.getElementById('tux-scene');
const LOOP = 8.2;
const BOX_YAW = -0.15;
const TUX_YAW = 0.92;
const PLUG_TRAVEL = 0.78;
const PLUG_PULLBACK = 0.16;
const BURST_TIMES = [1.21, 1.37, 1.52, 5.72, 5.88, 6.02];

const clamp01 = (v) => Math.min(1, Math.max(0, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smooth = (t) => {
  const x = clamp01(t);
  return x * x * (3 - 2 * x);
};
const easeInOut = (t) => {
  const x = clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
};
const easeOut = (t) => 1 - Math.pow(1 - clamp01(t), 3);
const easeOutBack = (t) => {
  const x = clamp01(t);
  const c1 = 1.70158;
  const c3 = c1 + 1;
  return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2);
};

function makeCanvas(width, height) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

function makeGlowTexture() {
  const canvas = makeCanvas(128, 128);
  const ctx = canvas.getContext('2d');
  const g = ctx.createRadialGradient(64, 64, 0, 64, 64, 64);
  g.addColorStop(0, 'rgba(255,255,255,1)');
  g.addColorStop(0.22, 'rgba(255,255,255,0.9)');
  g.addColorStop(0.55, 'rgba(255,255,255,0.28)');
  g.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, 128, 128);
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function makeFloorGlowTexture() {
  const canvas = makeCanvas(256, 128);
  const ctx = canvas.getContext('2d');
  const g = ctx.createRadialGradient(128, 64, 0, 128, 64, 128);
  g.addColorStop(0, 'rgba(255,255,255,0.9)');
  g.addColorStop(0.45, 'rgba(255,255,255,0.32)');
  g.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.save();
  ctx.translate(0, 64);
  ctx.scale(1, 0.5);
  ctx.translate(0, -64);
  ctx.fillStyle = g;
  ctx.fillRect(0, -64, 256, 384);
  ctx.restore();
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function makeShadowTexture() {
  const canvas = makeCanvas(256, 128);
  const ctx = canvas.getContext('2d');
  const g = ctx.createRadialGradient(128, 64, 4, 128, 64, 122);
  g.addColorStop(0, 'rgba(0,0,0,0.9)');
  g.addColorStop(0.55, 'rgba(0,0,0,0.55)');
  g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = g;
  ctx.save();
  ctx.translate(0, 64);
  ctx.scale(1, 0.5);
  ctx.translate(0, -64);
  ctx.fillRect(0, -64, 256, 384);
  ctx.restore();
  return new THREE.CanvasTexture(canvas);
}

function makeBackdropTexture() {
  const canvas = makeCanvas(1024, 512);
  const ctx = canvas.getContext('2d');
  const base = ctx.createLinearGradient(0, 0, 0, 512);
  base.addColorStop(0, '#0c1422');
  base.addColorStop(0.55, '#080c14');
  base.addColorStop(1, '#05070c');
  ctx.fillStyle = base;
  ctx.fillRect(0, 0, 1024, 512);

  const warm = ctx.createRadialGradient(210, 190, 10, 210, 190, 430);
  warm.addColorStop(0, 'rgba(252,111,0,0.34)');
  warm.addColorStop(0.45, 'rgba(252,111,0,0.12)');
  warm.addColorStop(1, 'rgba(252,111,0,0)');
  ctx.fillStyle = warm;
  ctx.fillRect(0, 0, 1024, 512);

  const cool = ctx.createRadialGradient(830, 175, 10, 830, 175, 420);
  cool.addColorStop(0, 'rgba(56,189,248,0.26)');
  cool.addColorStop(0.5, 'rgba(56,189,248,0.09)');
  cool.addColorStop(1, 'rgba(56,189,248,0)');
  ctx.fillStyle = cool;
  ctx.fillRect(0, 0, 1024, 512);

  const horizon = ctx.createLinearGradient(0, 300, 0, 512);
  horizon.addColorStop(0, 'rgba(56,189,248,0)');
  horizon.addColorStop(0.4, 'rgba(30,58,86,0.2)');
  horizon.addColorStop(1, 'rgba(4,7,12,0.55)');
  ctx.fillStyle = horizon;
  ctx.fillRect(0, 300, 1024, 212);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function drawQuestionTexture() {
  const canvas = makeCanvas(256, 256);
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, 256, 256);
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.font = '900 196px "Inter", "Segoe UI", system-ui, sans-serif';
  ctx.shadowColor = 'rgba(252,111,0,0.95)';
  ctx.shadowBlur = 34;
  ctx.fillStyle = '#ff9d2e';
  ctx.fillText('?', 128, 124);
  ctx.shadowBlur = 10;
  ctx.fillStyle = '#ffd166';
  ctx.fillText('?', 128, 124);
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function roundedRectPath(ctx, x, y, w, h, r) {
  const radius = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.lineTo(x + w - radius, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + radius);
  ctx.lineTo(x + w, y + h - radius);
  ctx.quadraticCurveTo(x + w, y + h, x + w - radius, y + h);
  ctx.lineTo(x + radius, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - radius);
  ctx.lineTo(x, y + radius);
  ctx.quadraticCurveTo(x, y, x + radius, y);
  ctx.closePath();
}

async function init() {
  if (!container) return;

  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (reducedMotion) {
    container.classList.add('is-static');
    return;
  }

  const probe = document.createElement('canvas');
  const hasWebGL = Boolean(probe.getContext('webgl2') || probe.getContext('webgl'));
  if (!hasWebGL) return;

  const params = new URLSearchParams(window.location.search);
  const requestedT = params.has('t') ? parseFloat(params.get('t')) : NaN;
  const freezeAt = Number.isFinite(requestedT)
    ? ((requestedT % LOOP) + LOOP) % LOOP
    : null;

  const renderer = new THREE.WebGLRenderer({
    antialias: true,
    powerPreference: 'high-performance',
  });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.08;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  renderer.domElement.className = 'tux-canvas';
  renderer.domElement.setAttribute('aria-hidden', 'true');
  container.appendChild(renderer.domElement);

  const scene = new THREE.Scene();
  scene.background = makeBackdropTexture();
  scene.fog = new THREE.Fog(0x070b12, 8.2, 16.5);

  const camera = new THREE.PerspectiveCamera(34, 720 / 340, 0.1, 60);
  const camBase = new THREE.Vector3(0.22, 1.58, 5.9);
  const camTarget = new THREE.Vector3(0.06, 0.92, 0.06);
  camera.position.copy(camBase);
  camera.lookAt(camTarget);

  const pmrem = new THREE.PMREMGenerator(renderer);
  const envScene = new RoomEnvironment();
  scene.environment = pmrem.fromScene(envScene, 0.04).texture;
  scene.environmentIntensity = 0.32;
  envScene.dispose?.();
  pmrem.dispose();

  /* Lighting */
  scene.add(new THREE.HemisphereLight(0xa8ccff, 0x1a1209, 0.6));

  const keyLight = new THREE.DirectionalLight(0xffe0bd, 2.6);
  keyLight.position.set(-4.2, 5.4, 5.2);
  keyLight.castShadow = true;
  keyLight.shadow.mapSize.set(1024, 1024);
  keyLight.shadow.camera.near = 1;
  keyLight.shadow.camera.far = 18;
  keyLight.shadow.camera.left = -5;
  keyLight.shadow.camera.right = 5;
  keyLight.shadow.camera.top = 5;
  keyLight.shadow.camera.bottom = -2;
  keyLight.shadow.bias = -0.0007;
  scene.add(keyLight);

  const fillLight = new THREE.DirectionalLight(0x6cc9ff, 1.15);
  fillLight.position.set(4.5, 3.2, 3.8);
  scene.add(fillLight);

  const rimLight = new THREE.DirectionalLight(0xff8f42, 2.1);
  rimLight.position.set(-4.8, 3.0, -3.2);
  scene.add(rimLight);

  const tuxLight = new THREE.PointLight(0xff9d45, 7, 5.5, 2);
  tuxLight.position.set(-1.45, 1.8, 1.5);
  scene.add(tuxLight);

  const socketLight = new THREE.PointLight(0x4fc3ff, 4.5, 4.8, 2);
  socketLight.position.set(1.65, 1.15, 1.3);
  scene.add(socketLight);

  /* Floor and atmosphere */
  const floor = new THREE.Mesh(
    new THREE.PlaneGeometry(34, 26),
    new THREE.MeshStandardMaterial({
      color: 0x0b1220,
      roughness: 0.62,
      metalness: 0.34,
      envMapIntensity: 0.55,
    })
  );
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = 0;
  floor.receiveShadow = true;
  scene.add(floor);

  const grid = new THREE.GridHelper(30, 60, 0x2b4566, 0x162538);
  grid.position.y = 0.004;
  grid.material.transparent = true;
  grid.material.opacity = 0.48;
  grid.material.depthWrite = false;
  scene.add(grid);

  const glowTex = makeGlowTexture();
  const floorGlowTex = makeFloorGlowTexture();
  const shadowTex = makeShadowTexture();

  const addFloorGlow = (x, z, color, opacity, width = 4.8, depth = 2.6) => {
    const mat = new THREE.MeshBasicMaterial({
      map: floorGlowTex,
      color,
      transparent: true,
      opacity,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
      toneMapped: false,
    });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(width, depth), mat);
    mesh.rotation.x = -Math.PI / 2;
    mesh.position.set(x, 0.007, z);
    scene.add(mesh);
    return mesh;
  };
  const warmPool = addFloorGlow(-1.65, 0.42, 0xff8a2b, 0.34);
  addFloorGlow(2.0, 0.15, 0x38bdf8, 0.26, 3.6, 2.2);

  const addBlobShadow = (x, z, width, depth, opacity = 0.72) => {
    const mat = new THREE.MeshBasicMaterial({
      map: shadowTex,
      transparent: true,
      opacity,
      depthWrite: false,
    });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(width, depth), mat);
    mesh.rotation.x = -Math.PI / 2;
    mesh.position.set(x, 0.011, z);
    scene.add(mesh);
    return mesh;
  };
  const tuxShadow = addBlobShadow(-1.78, 0.24, 2.85, 1.35, 0.8);
  addBlobShadow(2.02, 0.02, 2.25, 1.2, 0.72);

  /* Floating dust */
  const moteCount = 74;
  const motePositions = new Float32Array(moteCount * 3);
  const moteColors = new Float32Array(moteCount * 3);
  const warm = new THREE.Color(0xffa64d);
  const cool = new THREE.Color(0x63cfff);
  for (let i = 0; i < moteCount; i += 1) {
    motePositions[i * 3] = (Math.random() - 0.5) * 8.2;
    motePositions[i * 3 + 1] = 0.25 + Math.random() * 2.8;
    motePositions[i * 3 + 2] = -1.5 + Math.random() * 3.6;
    const c = Math.random() < 0.55 ? warm : cool;
    moteColors[i * 3] = c.r;
    moteColors[i * 3 + 1] = c.g;
    moteColors[i * 3 + 2] = c.b;
  }
  const moteGeo = new THREE.BufferGeometry();
  moteGeo.setAttribute('position', new THREE.BufferAttribute(motePositions, 3));
  moteGeo.setAttribute('color', new THREE.BufferAttribute(moteColors, 3));
  const motes = new THREE.Points(
    moteGeo,
    new THREE.PointsMaterial({
      size: 0.055,
      map: glowTex,
      transparent: true,
      opacity: 0.55,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      vertexColors: true,
      toneMapped: false,
    })
  );
  motes.frustumCulled = false;
  scene.add(motes);

  /* Tux model */
  const tuxPivot = new THREE.Group();
  const tuxBase = new THREE.Vector3(-1.78, 0, 0.22);
  tuxPivot.position.copy(tuxBase);
  tuxPivot.rotation.y = TUX_YAW;
  scene.add(tuxPivot);

  const tuxHand = new THREE.Object3D();
  tuxHand.position.set(0.72, 0.86, 0.24);
  tuxPivot.add(tuxHand);

  let mixer = null;
  const actions = {};
  let currentAction = null;
  let currentName = '';
  let tuxLoaded = false;

  const switchAction = (name, fade = 0.16) => {
    if (name === currentName) return;
    const next = actions[name];
    if (!next) return;
    const prev = currentAction;
    next.reset();
    next.enabled = true;
    next.setEffectiveTimeScale(1);
    next.setEffectiveWeight(1);
    if (fade > 0) next.fadeIn(fade);
    next.play();
    if (prev && prev !== next) prev.fadeOut(Math.max(fade, 0.01));
    currentAction = next;
    currentName = name;
  };

  const resetActions = () => {
    if (!mixer) return;
    Object.values(actions).forEach((action) => {
      action.stop();
      action.reset();
      action.enabled = true;
      action.setEffectiveWeight(1);
    });
    currentAction = null;
    currentName = '';
    const idle = actions['idle-loop'];
    if (idle) {
      idle.play();
      currentAction = idle;
      currentName = 'idle-loop';
    }
  };

  const loader = new GLTFLoader();
  const tuxGltf = await loader.loadAsync(new URL('./models/tux.glb', import.meta.url).href);
  const tuxRoot = tuxGltf.scene;
  tuxRoot.traverse((obj) => {
    if (!obj.isMesh) return;
    obj.castShadow = true;
    obj.receiveShadow = true;
    if (obj.material) {
      obj.material.envMapIntensity = 0.85;
      if ('roughness' in obj.material && obj.material.roughness < 0.2) {
        obj.material.roughness = 0.42;
      }
    }
  });

  const tuxBox = new THREE.Box3().setFromObject(tuxRoot);
  const tuxSize = tuxBox.getSize(new THREE.Vector3());
  const tuxCenter = tuxBox.getCenter(new THREE.Vector3());
  const tuxScale = 1.86 / tuxSize.y;
  tuxRoot.scale.setScalar(tuxScale);
  tuxRoot.position.set(
    -tuxCenter.x * tuxScale,
    -tuxBox.min.y * tuxScale,
    -tuxCenter.z * tuxScale
  );
  tuxPivot.add(tuxRoot);

  mixer = new THREE.AnimationMixer(tuxRoot);
  tuxGltf.animations.forEach((clip) => {
    if (!['idle-loop', 'stun-begin', 'stun-end', 'stun-loop', 'sad-loop'].includes(clip.name)) return;
    const action = mixer.clipAction(clip);
    if (clip.name === 'stun-begin' || clip.name === 'stun-end') {
      action.setLoop(THREE.LoopOnce, 1);
      action.clampWhenFinished = true;
    }
    actions[clip.name] = action;
  });
  if (actions['idle-loop']) {
    resetActions();
  }
  tuxLoaded = true;

  /* Wing bones for the apology pose (act 2) */
  const wingL = tuxRoot.getObjectByName('Left Arm');
  const wingR = tuxRoot.getObjectByName('Right Arm');
  const wingLRest = wingL ? wingL.quaternion.clone() : null;
  const wingRRest = wingR ? wingR.quaternion.clone() : null;
  const wingOffsetL = new THREE.Quaternion();
  const wingOffsetR = new THREE.Quaternion();
  const wingAxis = new THREE.Vector3(0, 0, 1);
  const WING_SPREAD = 0.85;
  const WING_LIFT = 0.45;
  const applyWingPose = (spread, lift) => {
    if (!wingL || !wingR) return;
    wingOffsetL.setFromAxisAngle(wingAxis, spread * WING_SPREAD);
    wingOffsetR.setFromAxisAngle(wingAxis, -spread * WING_SPREAD);
    wingL.quaternion.copy(wingLRest).multiply(wingOffsetL);
    wingR.quaternion.copy(wingRRest).multiply(wingOffsetR);
    wingL.rotateX(lift * WING_LIFT);
    wingR.rotateX(-lift * WING_LIFT);
  };

  /* Link box */
  const boxGroup = new THREE.Group();
  const boxBase = new THREE.Vector3(2.02, 0, -0.04);
  boxGroup.position.copy(boxBase);
  boxGroup.rotation.y = BOX_YAW;
  scene.add(boxGroup);

  const boxShellMat = new THREE.MeshStandardMaterial({
    color: 0x172334,
    roughness: 0.32,
    metalness: 0.7,
    envMapIntensity: 1.05,
  });
  const boxBody = new THREE.Mesh(new RoundedBoxGeometry(1.3, 1.86, 1.02, 5, 0.12), boxShellMat);
  boxBody.position.set(0, 0.96, 0);
  boxBody.castShadow = true;
  boxBody.receiveShadow = true;
  boxGroup.add(boxBody);

  const frontPanelMat = new THREE.MeshStandardMaterial({
    color: 0x0d1623,
    roughness: 0.45,
    metalness: 0.55,
    envMapIntensity: 0.8,
  });
  const frontPanel = new THREE.Mesh(
    new RoundedBoxGeometry(0.98, 1.44, 0.07, 3, 0.055),
    frontPanelMat
  );
  frontPanel.position.set(0, 1.04, 0.505);
  frontPanel.castShadow = true;
  boxGroup.add(frontPanel);

  const accentMat = new THREE.MeshStandardMaterial({
    color: 0xfc6f00,
    emissive: 0xfc6f00,
    emissiveIntensity: 1.7,
    roughness: 0.32,
    metalness: 0.3,
    toneMapped: false,
  });
  const accent = new THREE.Mesh(new RoundedBoxGeometry(0.82, 0.065, 0.06, 2, 0.03), accentMat);
  accent.position.set(0, 1.67, 0.54);
  boxGroup.add(accent);

  const screenCanvas = makeCanvas(512, 220);
  const screenCtx = screenCanvas.getContext('2d');
  const screenTex = new THREE.CanvasTexture(screenCanvas);
  screenTex.colorSpace = THREE.SRGBColorSpace;
  screenTex.anisotropy = 4;

  let lastGlitch = null;
  const drawScreen = (glitch = false) => {
    const ctx = screenCtx;
    ctx.clearRect(0, 0, 512, 220);
    ctx.fillStyle = '#03060b';
    ctx.fillRect(0, 0, 512, 220);

    ctx.save();
    roundedRectPath(ctx, 10, 10, 492, 200, 20);
    ctx.clip();
    const bg = ctx.createLinearGradient(0, 0, 0, 220);
    bg.addColorStop(0, '#07111b');
    bg.addColorStop(1, '#03060a');
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, 512, 220);

    ctx.font = '700 22px "JetBrains Mono", "Liberation Mono", monospace';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = 'rgba(148,163,184,0.82)';
    ctx.textAlign = 'left';
    ctx.fillText('LINK STATUS', 30, 40);

    ctx.beginPath();
    ctx.arc(476, 38, 7, 0, Math.PI * 2);
    ctx.fillStyle = glitch ? '#fde047' : '#fb7185';
    ctx.fill();

    const jitter = glitch ? Math.sin(performance.now() * 0.07) * 8 : 0;
    ctx.font = '800 86px "JetBrains Mono", "Liberation Mono", monospace';
    ctx.textAlign = 'center';
    if (glitch) {
      ctx.fillStyle = 'rgba(56,189,248,0.65)';
      ctx.fillText('NO LINK', 256 - 5, 121);
      ctx.fillStyle = 'rgba(252,111,0,0.75)';
      ctx.fillText('NO LINK', 256 + 5, 126);
    }
    ctx.fillStyle = glitch ? '#fde68a' : '#fb7185';
    ctx.fillText('NO LINK', 256 + jitter, 124);

    ctx.font = '600 20px "JetBrains Mono", "Liberation Mono", monospace';
    ctx.fillStyle = 'rgba(125,211,252,0.72)';
    ctx.fillText('route unreachable', 256, 181);

    ctx.fillStyle = 'rgba(255,255,255,0.035)';
    for (let y = 0; y < 220; y += 4) ctx.fillRect(0, y, 512, 1);
    ctx.restore();

    roundedRectPath(ctx, 10, 10, 492, 200, 20);
    ctx.strokeStyle = glitch ? 'rgba(253,224,71,0.65)' : 'rgba(251,113,133,0.4)';
    ctx.lineWidth = 3;
    ctx.stroke();
    screenTex.needsUpdate = true;
    lastGlitch = glitch;
  };
  drawScreen(false);

  const screenFrame = new THREE.Mesh(
    new RoundedBoxGeometry(0.9, 0.44, 0.05, 3, 0.05),
    new THREE.MeshStandardMaterial({
      color: 0x060b12,
      roughness: 0.42,
      metalness: 0.55,
      emissive: 0x0b1522,
      emissiveIntensity: 0.8,
    })
  );
  screenFrame.position.set(0, 1.37, 0.535);
  boxGroup.add(screenFrame);

  const screenMesh = new THREE.Mesh(
    new THREE.PlaneGeometry(0.82, 0.355),
    new THREE.MeshBasicMaterial({
      map: screenTex,
      toneMapped: false,
      transparent: true,
    })
  );
  screenMesh.position.set(0, 1.37, 0.563);
  boxGroup.add(screenMesh);

  const ledGeo = new THREE.SphereGeometry(0.042, 16, 12);
  const ledMatRed = new THREE.MeshStandardMaterial({
    color: 0xfb7185,
    emissive: 0xfb7185,
    emissiveIntensity: 2.6,
    roughness: 0.25,
    toneMapped: false,
  });
  const ledMatAmber = new THREE.MeshStandardMaterial({
    color: 0xf59e0b,
    emissive: 0xf59e0b,
    emissiveIntensity: 1.2,
    roughness: 0.25,
    toneMapped: false,
  });
  const ledMatGreen = new THREE.MeshStandardMaterial({
    color: 0x34d399,
    emissive: 0x34d399,
    emissiveIntensity: 0.55,
    roughness: 0.25,
    toneMapped: false,
  });
  const redLed = new THREE.Mesh(ledGeo, ledMatRed);
  redLed.position.set(-0.26, 1.02, 0.57);
  boxGroup.add(redLed);
  const amberLed = new THREE.Mesh(ledGeo, ledMatAmber);
  amberLed.position.set(0, 1.02, 0.57);
  boxGroup.add(amberLed);
  const greenLed = new THREE.Mesh(ledGeo, ledMatGreen);
  greenLed.position.set(0.26, 1.02, 0.57);
  boxGroup.add(greenLed);

  const ventMat = new THREE.MeshStandardMaterial({
    color: 0x04080d,
    roughness: 0.6,
    metalness: 0.4,
  });
  for (let i = 0; i < 3; i += 1) {
    const vent = new THREE.Mesh(new RoundedBoxGeometry(0.56, 0.026, 0.03, 2, 0.012), ventMat);
    vent.position.set(0, 0.82 - i * 0.075, 0.565);
    boxGroup.add(vent);
  }

  const portHousingMat = new THREE.MeshStandardMaterial({
    color: 0x0b3754,
    roughness: 0.26,
    metalness: 0.75,
    envMapIntensity: 1.1,
  });
  const portHousing = new THREE.Mesh(
    new THREE.CylinderGeometry(0.245, 0.26, 0.3, 36, 1, false),
    portHousingMat
  );
  portHousing.rotation.z = Math.PI / 2;
  portHousing.position.set(-0.74, 0.92, 0.06);
  portHousing.castShadow = true;
  boxGroup.add(portHousing);

  const portRingMat = new THREE.MeshStandardMaterial({
    color: 0x7dd3fc,
    emissive: 0x38bdf8,
    emissiveIntensity: 1.25,
    roughness: 0.25,
    metalness: 0.45,
    toneMapped: false,
  });
  const portRing = new THREE.Mesh(new THREE.TorusGeometry(0.205, 0.038, 16, 40), portRingMat);
  portRing.rotation.y = Math.PI / 2;
  portRing.position.set(-0.892, 0.92, 0.06);
  boxGroup.add(portRing);

  const portVoid = new THREE.Mesh(
    new THREE.CircleGeometry(0.175, 32),
    new THREE.MeshBasicMaterial({ color: 0x010409, toneMapped: false })
  );
  portVoid.rotation.y = -Math.PI / 2;
  portVoid.position.set(-0.889, 0.92, 0.06);
  boxGroup.add(portVoid);

  const pinMat = new THREE.MeshStandardMaterial({
    color: 0xbae6fd,
    emissive: 0x38bdf8,
    emissiveIntensity: 2.2,
    roughness: 0.3,
    metalness: 0.5,
    toneMapped: false,
  });
  const pinGeo = new THREE.SphereGeometry(0.025, 12, 10);
  const pinA = new THREE.Mesh(pinGeo, pinMat);
  pinA.position.set(-0.896, 0.986, 0.018);
  boxGroup.add(pinA);
  const pinB = new THREE.Mesh(pinGeo, pinMat);
  pinB.position.set(-0.896, 0.854, 0.102);
  boxGroup.add(pinB);

  const portAnchor = new THREE.Object3D();
  portAnchor.position.set(-0.9, 0.92, 0.06);
  boxGroup.add(portAnchor);

  /* Plug and cable */
  const plugGroup = new THREE.Group();
  plugGroup.rotation.y = BOX_YAW;
  scene.add(plugGroup);

  const plugBodyMat = new THREE.MeshStandardMaterial({
    color: 0xff7b1c,
    roughness: 0.3,
    metalness: 0.2,
    emissive: 0x4a1a00,
    emissiveIntensity: 0.35,
    envMapIntensity: 1,
  });
  const plugBody = new THREE.Mesh(new RoundedBoxGeometry(0.52, 0.38, 0.34, 4, 0.1), plugBodyMat);
  plugBody.castShadow = true;
  plugBody.receiveShadow = true;
  plugGroup.add(plugBody);

  const plugCollar = new THREE.Mesh(
    new RoundedBoxGeometry(0.11, 0.4, 0.36, 3, 0.045),
    new THREE.MeshStandardMaterial({
      color: 0xd95700,
      roughness: 0.38,
      metalness: 0.3,
      envMapIntensity: 0.85,
    })
  );
  plugCollar.position.set(-0.215, 0, 0);
  plugCollar.castShadow = true;
  plugGroup.add(plugCollar);

  const plugHighlight = new THREE.Mesh(
    new RoundedBoxGeometry(0.28, 0.035, 0.03, 2, 0.014),
    new THREE.MeshStandardMaterial({
      color: 0xffd6a8,
      roughness: 0.35,
      metalness: 0.1,
      emissive: 0x7c3a00,
      emissiveIntensity: 0.25,
    })
  );
  plugHighlight.position.set(0.03, 0.145, 0.172);
  plugGroup.add(plugHighlight);

  const plugBulbMat = new THREE.MeshStandardMaterial({
    color: 0xffe4a3,
    emissive: 0xffb02e,
    emissiveIntensity: 1.4,
    roughness: 0.25,
    toneMapped: false,
  });
  const plugBulb = new THREE.Mesh(new THREE.SphereGeometry(0.032, 12, 10), plugBulbMat);
  plugBulb.position.set(0.06, 0.13, 0.178);
  plugGroup.add(plugBulb);

  const prongMat = new THREE.MeshStandardMaterial({
    color: 0xe7eef7,
    roughness: 0.16,
    metalness: 0.96,
    envMapIntensity: 1.25,
  });
  const prongGeo = new RoundedBoxGeometry(0.27, 0.082, 0.07, 3, 0.024);
  const prongA = new THREE.Mesh(prongGeo, prongMat);
  prongA.position.set(0.375, 0.092, 0);
  prongA.castShadow = true;
  plugGroup.add(prongA);
  const prongB = new THREE.Mesh(prongGeo, prongMat);
  prongB.position.set(0.375, -0.092, 0);
  prongB.castShadow = true;
  plugGroup.add(prongB);

  const cableMat = new THREE.MeshStandardMaterial({
    color: 0xe53b45,
    roughness: 0.36,
    metalness: 0.16,
    emissive: 0x350507,
    emissiveIntensity: 0.18,
    envMapIntensity: 0.9,
  });

  const TUBE_SEGMENTS = 42;
  const RADIAL_SEGMENTS = 10;
  const CABLE_RADIUS = 0.055;
  const cableGeo = new THREE.BufferGeometry();
  const tubeVertexCount = (TUBE_SEGMENTS + 1) * (RADIAL_SEGMENTS + 1);
  const tubePositions = new Float32Array(tubeVertexCount * 3);
  const tubeNormals = new Float32Array(tubeVertexCount * 3);
  const tubeIndices = [];
  for (let i = 1; i <= TUBE_SEGMENTS; i += 1) {
    for (let j = 1; j <= RADIAL_SEGMENTS; j += 1) {
      const a = (RADIAL_SEGMENTS + 1) * (i - 1) + (j - 1);
      const b = (RADIAL_SEGMENTS + 1) * i + (j - 1);
      const c = (RADIAL_SEGMENTS + 1) * i + j;
      const d = (RADIAL_SEGMENTS + 1) * (i - 1) + j;
      tubeIndices.push(a, b, d, b, c, d);
    }
  }
  cableGeo.setIndex(tubeIndices);
  cableGeo.setAttribute('position', new THREE.BufferAttribute(tubePositions, 3));
  cableGeo.setAttribute('normal', new THREE.BufferAttribute(tubeNormals, 3));
  const cableMesh = new THREE.Mesh(cableGeo, cableMat);
  cableMesh.frustumCulled = false;
  cableMesh.castShadow = true;
  scene.add(cableMesh);

  const updateCableGeometry = (curve) => {
    const frames = curve.computeFrenetFrames(TUBE_SEGMENTS, false);
    let ptr = 0;
    for (let i = 0; i <= TUBE_SEGMENTS; i += 1) {
      const p = curve.getPointAt(i / TUBE_SEGMENTS);
      const N = frames.normals[i];
      const B = frames.binormals[i];
      for (let j = 0; j <= RADIAL_SEGMENTS; j += 1) {
        const v = (j / RADIAL_SEGMENTS) * Math.PI * 2;
        const sin = Math.sin(v);
        const cos = -Math.cos(v);
        const nx = cos * N.x + sin * B.x;
        const ny = cos * N.y + sin * B.y;
        const nz = cos * N.z + sin * B.z;
        tubePositions[ptr] = p.x + CABLE_RADIUS * nx;
        tubePositions[ptr + 1] = p.y + CABLE_RADIUS * ny;
        tubePositions[ptr + 2] = p.z + CABLE_RADIUS * nz;
        tubeNormals[ptr] = nx;
        tubeNormals[ptr + 1] = ny;
        tubeNormals[ptr + 2] = nz;
        ptr += 3;
      }
    }
    cableGeo.attributes.position.needsUpdate = true;
    cableGeo.attributes.normal.needsUpdate = true;
  };

  /* Spark particles */
  const PARTICLE_COUNT = 96;
  const particlePositions = new Float32Array(PARTICLE_COUNT * 3);
  const particleColors = new Float32Array(PARTICLE_COUNT * 3);
  const particleBaseColors = new Float32Array(PARTICLE_COUNT * 3);
  const particleVelocities = new Float32Array(PARTICLE_COUNT * 3);
  const particleLife = new Float32Array(PARTICLE_COUNT);
  const particleMaxLife = new Float32Array(PARTICLE_COUNT);
  for (let i = 0; i < PARTICLE_COUNT; i += 1) {
    particlePositions[i * 3 + 1] = -20;
  }
  const particleGeo = new THREE.BufferGeometry();
  particleGeo.setAttribute('position', new THREE.BufferAttribute(particlePositions, 3));
  particleGeo.setAttribute('color', new THREE.BufferAttribute(particleColors, 3));
  const particles = new THREE.Points(
    particleGeo,
    new THREE.PointsMaterial({
      size: 0.16,
      map: glowTex,
      transparent: true,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      vertexColors: true,
      toneMapped: false,
      opacity: 1,
    })
  );
  particles.frustumCulled = false;
  scene.add(particles);
  let particleCursor = 0;
  const sparkPalette = [
    new THREE.Color(0xfff7cc),
    new THREE.Color(0xfde047),
    new THREE.Color(0xfb923c),
    new THREE.Color(0xfff1a8),
  ];

  const spawnBurst = (origin, count = 26, power = 1) => {
    for (let n = 0; n < count; n += 1) {
      const idx = particleCursor;
      particleCursor = (particleCursor + 1) % PARTICLE_COUNT;
      const a = Math.random() * Math.PI * 2;
      const up = 0.15 + Math.random() * 1.15;
      const out = 0.3 + Math.random() * 1.05;
      const dirX = -0.3 - out * 0.75;
      const dirY = up;
      const dirZ = Math.cos(a) * 0.9 + 0.25;
      const len = Math.hypot(dirX, dirY, dirZ) || 1;
      const speed = (1.1 + Math.random() * 2.6) * power;
      particlePositions[idx * 3] = origin.x + (Math.random() - 0.5) * 0.08;
      particlePositions[idx * 3 + 1] = origin.y + (Math.random() - 0.5) * 0.12;
      particlePositions[idx * 3 + 2] = origin.z + (Math.random() - 0.5) * 0.08;
      particleVelocities[idx * 3] = (dirX / len) * speed;
      particleVelocities[idx * 3 + 1] = (dirY / len) * speed + 0.35;
      particleVelocities[idx * 3 + 2] = (dirZ / len) * speed;
      const color = sparkPalette[Math.floor(Math.random() * sparkPalette.length)];
      particleBaseColors[idx * 3] = color.r;
      particleBaseColors[idx * 3 + 1] = color.g;
      particleBaseColors[idx * 3 + 2] = color.b;
      particleColors[idx * 3] = color.r;
      particleColors[idx * 3 + 1] = color.g;
      particleColors[idx * 3 + 2] = color.b;
      const life = 0.32 + Math.random() * 0.5;
      particleLife[idx] = life;
      particleMaxLife[idx] = life;
    }
    particleGeo.attributes.position.needsUpdate = true;
    particleGeo.attributes.color.needsUpdate = true;
  };

  const updateParticles = (dt) => {
    let changed = false;
    for (let i = 0; i < PARTICLE_COUNT; i += 1) {
      if (particleLife[i] <= 0) continue;
      particleLife[i] -= dt;
      changed = true;
      if (particleLife[i] <= 0) {
        particlePositions[i * 3 + 1] = -20;
        particleColors[i * 3] = 0;
        particleColors[i * 3 + 1] = 0;
        particleColors[i * 3 + 2] = 0;
        continue;
      }
      particleVelocities[i * 3 + 1] -= 5.4 * dt;
      const drag = Math.max(0, 1 - 1.15 * dt);
      particleVelocities[i * 3] *= drag;
      particleVelocities[i * 3 + 2] *= drag;
      particlePositions[i * 3] += particleVelocities[i * 3] * dt;
      particlePositions[i * 3 + 1] += particleVelocities[i * 3 + 1] * dt;
      particlePositions[i * 3 + 2] += particleVelocities[i * 3 + 2] * dt;
      if (particlePositions[i * 3 + 1] < 0.02) {
        particlePositions[i * 3 + 1] = 0.02;
        particleVelocities[i * 3 + 1] *= -0.35;
      }
      const fade = clamp01(particleLife[i] / particleMaxLife[i]);
      const brightness = 0.3 + 0.7 * Math.pow(fade, 0.55);
      particleColors[i * 3] = particleBaseColors[i * 3] * brightness;
      particleColors[i * 3 + 1] = particleBaseColors[i * 3 + 1] * brightness;
      particleColors[i * 3 + 2] = particleBaseColors[i * 3 + 2] * brightness;
    }
    if (changed) {
      particleGeo.attributes.position.needsUpdate = true;
      particleGeo.attributes.color.needsUpdate = true;
    }
  };

  const clearParticles = () => {
    particleLife.fill(0);
    particleColors.fill(0);
    for (let i = 0; i < PARTICLE_COUNT; i += 1) particlePositions[i * 3 + 1] = -20;
    particleGeo.attributes.position.needsUpdate = true;
    particleGeo.attributes.color.needsUpdate = true;
  };

  /* Electric flashes, glow sprites, light */
  const flashSprite = new THREE.Sprite(
    new THREE.SpriteMaterial({
      map: glowTex,
      color: 0xffd27a,
      transparent: true,
      opacity: 0,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      toneMapped: false,
    })
  );
  flashSprite.scale.setScalar(0.01);
  scene.add(flashSprite);

  const portGlow = new THREE.Sprite(
    new THREE.SpriteMaterial({
      map: glowTex,
      color: 0x55c8ff,
      transparent: true,
      opacity: 0.35,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      toneMapped: false,
    })
  );
  portGlow.scale.set(1.15, 1.15, 1);
  scene.add(portGlow);

  const flashLight = new THREE.PointLight(0xffd166, 0, 4.8, 2);
  scene.add(flashLight);

  const ARC_COUNT = 8;
  const ARC_SEGMENTS = 4;
  const arcPoints = new Float32Array(ARC_COUNT * ARC_SEGMENTS * 2 * 3);
  const arcGeo = new THREE.BufferGeometry();
  arcGeo.setAttribute('position', new THREE.BufferAttribute(arcPoints, 3));
  const arcMat = new THREE.LineBasicMaterial({
    color: 0xfff3b0,
    transparent: true,
    opacity: 0,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
    toneMapped: false,
  });
  const arcs = new THREE.LineSegments(arcGeo, arcMat);
  arcs.frustumCulled = false;
  scene.add(arcs);

  const updateArcs = (origin, amount, phase) => {
    arcMat.opacity = amount > 0.06 ? clamp01(amount) * 0.95 : 0;
    if (amount <= 0.06) return;
    let ptr = 0;
    for (let a = 0; a < ARC_COUNT; a += 1) {
      const angle = (a / ARC_COUNT) * Math.PI * 2 + phase * 0.7;
      const dir = new THREE.Vector3(
        -0.55 + Math.cos(angle) * 0.85,
        Math.sin(angle) * 0.8 + 0.18,
        (Math.sin(phase * 1.7 + a) * 0.65)
      ).normalize();
      let px = origin.x;
      let py = origin.y;
      let pz = origin.z;
      for (let s = 0; s < ARC_SEGMENTS; s += 1) {
        const step = 0.1 + Math.random() * 0.14;
        const nx = px + dir.x * step + (Math.random() - 0.5) * 0.1;
        const ny = py + dir.y * step + (Math.random() - 0.5) * 0.1;
        const nz = pz + dir.z * step + (Math.random() - 0.5) * 0.1;
        arcPoints[ptr] = px;
        arcPoints[ptr + 1] = py;
        arcPoints[ptr + 2] = pz;
        arcPoints[ptr + 3] = nx;
        arcPoints[ptr + 4] = ny;
        arcPoints[ptr + 5] = nz;
        ptr += 6;
        px = nx;
        py = ny;
        pz = nz;
      }
    }
    arcGeo.attributes.position.needsUpdate = true;
  };

  /* Question mark */
  const questionMat = new THREE.SpriteMaterial({
    map: drawQuestionTexture(),
    transparent: true,
    opacity: 0,
    depthWrite: false,
    toneMapped: false,
  });
  const question = new THREE.Sprite(questionMat);
  question.scale.setScalar(0.01);
  scene.add(question);

  /* Apology bubble (act 2) */
  const drawSorryTexture = () => {
    const canvas = makeCanvas(512, 256);
    const ctx = canvas.getContext('2d');
    ctx.clearRect(0, 0, 512, 256);
    ctx.fillStyle = 'rgba(8,12,20,0.92)';
    ctx.strokeStyle = 'rgba(125,211,252,0.85)';
    ctx.lineWidth = 6;
    roundedRectPath(ctx, 26, 30, 460, 150, 42);
    ctx.fill();
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(180, 176);
    ctx.lineTo(140, 236);
    ctx.lineTo(230, 178);
    ctx.closePath();
    ctx.fillStyle = 'rgba(8,12,20,0.92)';
    ctx.fill();
    ctx.stroke();
    ctx.font = '800 64px "Inter", "Segoe UI", system-ui, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = '#e8f4ff';
    ctx.fillText('sorry! :(', 256, 108);
    const tex = new THREE.CanvasTexture(canvas);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  };
  const sorryMat = new THREE.SpriteMaterial({
    map: drawSorryTexture(),
    transparent: true,
    opacity: 0,
    depthWrite: false,
    toneMapped: false,
  });
  const sorryBubble = new THREE.Sprite(sorryMat);
  sorryBubble.scale.setScalar(0.01);
  scene.add(sorryBubble);

  /* Pointer parallax */
  let pointerTargetX = 0;
  let pointerTargetY = 0;
  let pointerX = 0;
  let pointerY = 0;
  container.addEventListener('pointermove', (event) => {
    if (event.pointerType === 'touch') return;
    const rect = container.getBoundingClientRect();
    pointerTargetX = clamp01((event.clientX - rect.left) / rect.width) * 2 - 1;
    pointerTargetY = clamp01((event.clientY - rect.top) / rect.height) * 2 - 1;
  });
  container.addEventListener('pointerleave', () => {
    pointerTargetX = 0;
    pointerTargetY = 0;
  });

  /* Timeline helpers */
  const getPlugOffset = (t) => {
    if (t < 0.48) return 0;
    if (t < 0.86) return lerp(0, -PLUG_PULLBACK, smooth((t - 0.48) / 0.38));
    if (t < 1.24) return lerp(-PLUG_PULLBACK, PLUG_TRAVEL, easeInOut((t - 0.86) / 0.38));
    if (t < 1.6) return PLUG_TRAVEL;
    if (t < 2.1) return lerp(PLUG_TRAVEL, 0, easeOut((t - 1.6) / 0.5));
    if (t < 5.15) return 0;
    if (t < 5.4) return lerp(0, -PLUG_PULLBACK, smooth((t - 5.15) / 0.25));
    if (t < 5.7) return lerp(-PLUG_PULLBACK, PLUG_TRAVEL, easeInOut((t - 5.4) / 0.3));
    if (t < 5.98) return PLUG_TRAVEL;
    if (t < 6.3) return lerp(PLUG_TRAVEL, -0.14, easeOut((t - 5.98) / 0.32));
    if (t < 6.75) return lerp(-0.14, -0.035, smooth((t - 6.3) / 0.45));
    if (t < 7.6) return -0.035;
    return lerp(-0.035, 0, easeInOut((t - 7.6) / 0.6));
  };

  const getPlugDroop = (t) => {
    if (t < 6.0) return 0;
    if (t < 6.7) return lerp(0, -0.1, easeOut((t - 6.0) / 0.7));
    if (t < 7.5) return -0.1;
    return lerp(-0.1, 0, easeInOut((t - 7.5) / 0.7));
  };

  /* Cable drop: the plug slips from his wing right after the shock,
     lies on the floor during the apology, then he picks it up. */
  const getPlugDrop = (t) => {
    const d = { x: 0, y: 0, z: 0, rot: 0, spin: 0 };
    if (t < 1.9 || t >= 8.1) return d;
    if (t < 2.5) {
      const k = (t - 1.9) / 0.6;
      const fall = k * k;
      d.y = -0.72 * fall;
      d.x = 0.18 * fall;
      d.z = 0.3 * fall;
      d.rot = 1.5 * fall;
      d.spin = fall * 2.4;
      return d;
    }
    if (t < 4.55) {
      d.y = -0.72;
      d.x = 0.18;
      d.z = 0.3;
      d.rot = 1.5;
      const settle = Math.exp(-(t - 2.5) * 7) * Math.sin((t - 2.5) * 24) * 0.045;
      d.y += settle;
      return d;
    }
    if (t < 5.15) {
      const k = easeInOut((t - 4.55) / 0.6);
      d.y = lerp(-0.72, 0, k);
      d.x = lerp(0.18, 0, k);
      d.z = lerp(0.3, 0, k);
      d.rot = lerp(1.5, 0, k);
      return d;
    }
    return d;
  };

  const getWingPose = (t) => {
    if (t < 2.9) return { spread: 0, lift: 0 };
    if (t < 3.35) {
      const k = smooth((t - 2.9) / 0.45);
      return { spread: k, lift: k };
    }
    if (t < 4.15) return { spread: 1, lift: 1 };
    if (t < 4.6) {
      const k = 1 - smooth((t - 4.15) / 0.45);
      return { spread: k, lift: k };
    }
    return { spread: 0, lift: 0 };
  };

  const getSorryPose = (t) => {
    if (t < 2.95 || t >= 4.7) return 0;
    if (t < 3.45) return smooth((t - 2.95) / 0.5);
    if (t < 4.15) return 1;
    return 1 - smooth((t - 4.15) / 0.55);
  };

  const getCamZ = (t) => {
    if (t < 2.4 || t >= 7.4) return camBase.z;
    if (t < 3.6) return lerp(camBase.z, 5.45, smooth((t - 2.4) / 1.2));
    if (t < 5.6) return 5.45;
    return lerp(5.45, camBase.z, smooth((t - 5.6) / 1.8));
  };

  const getFlash = (t) => {
    let value = 0;
    for (let i = 0; i < BURST_TIMES.length; i += 1) {
      const d = (t - BURST_TIMES[i]) / 0.058;
      value += Math.exp(-d * d) * (i === 2 ? 0.72 : 1);
    }
    return Math.min(1.35, value);
  };

  const portPos = new THREE.Vector3();
  const plugRestVector = new THREE.Vector3();
  const plugTarget = new THREE.Vector3();
  const axis = new THREE.Vector3(1, 0, 0);
  const cableStart = new THREE.Vector3();
  const cableEnd = new THREE.Vector3();
  const c1 = new THREE.Vector3();
  const c2 = new THREE.Vector3();

  let prevT = 0;
  let fired = BURST_TIMES.map(() => false);
  let simTime = 0;

  const updateScene = (t, dt) => {
    const flash = getFlash(t);
    const contact = (t >= 1.2 && t < 1.6) || (t >= 5.66 && t < 6.05);

    if (mixer && tuxLoaded) {
      let clipName = 'idle-loop';
      if (t >= 1.26 && t < 1.52) clipName = 'stun-begin';
      else if (t >= 1.52 && t < 2.3) clipName = 'stun-loop';
      else if (t >= 2.3 && t < 3.0) clipName = 'stun-end';
      else if (t >= 3.0 && t < 5.6) clipName = 'sad-loop';
      else if (t >= 5.6 && t < 5.9) clipName = 'stun-begin';
      else if (t >= 5.9 && t < 6.8) clipName = 'stun-loop';
      else if (t >= 6.8) clipName = 'sad-loop';
      if (t < prevT) {
        resetActions();
      } else if (clipName === 'stun-begin') {
        switchAction(clipName, 0.08);
      } else if (clipName === 'stun-loop') {
        switchAction(clipName, 0.1);
      } else if (clipName === 'sad-loop') {
        switchAction(clipName, 0.24);
      } else {
        switchAction(clipName, t > 4 ? 0.3 : 0.12);
      }
      mixer.update(dt);
    }

    /* Tux body performance */
    let tx = tuxBase.x;
    let ty = 0;
    let tz = tuxBase.z;
    let tzRot = 0;
    let txRot = 0;
    let tyRot = TUX_YAW;
    if (t < 0.48) {
      ty = Math.sin(t * 2.4) * 0.008;
    } else if (t < 0.86) {
      const k = smooth((t - 0.48) / 0.38);
      tx -= 0.06 * k;
      tzRot += 0.04 * k;
      tyRot -= 0.04 * k;
      ty = -0.01 * k;
    } else if (t < 1.24) {
      const k = easeInOut((t - 0.86) / 0.38);
      tx = lerp(tuxBase.x - 0.06, tuxBase.x + 0.16, k);
      tz = lerp(tuxBase.z, tuxBase.z + 0.14, k);
      tzRot = lerp(0.04, -0.075, k);
      tyRot = lerp(TUX_YAW - 0.04, TUX_YAW + 0.16, k);
      txRot = -0.03 * k;
    } else if (t < 1.58) {
      tx = tuxBase.x + 0.16 + Math.sin(t * 108) * 0.022;
      tz = tuxBase.z + 0.14;
      tzRot = -0.075 + Math.sin(t * 93) * 0.04;
      tyRot = TUX_YAW + 0.16 + Math.sin(t * 111) * 0.022;
      txRot = -0.03 + Math.sin(t * 101) * 0.025;
    } else if (t < 2.0) {
      /* Recoil from the first shock */
      const k = easeOut((t - 1.58) / 0.42);
      tx = lerp(tuxBase.x + 0.16, tuxBase.x - 0.1, k);
      ty = Math.sin(clamp01((t - 1.58) / 0.3) * Math.PI) * 0.08;
      tz = lerp(tuxBase.z + 0.14, tuxBase.z, k);
      tzRot = lerp(-0.075, 0.08, k);
      tyRot = lerp(TUX_YAW + 0.16, TUX_YAW - 0.02, k);
      txRot = lerp(-0.03, 0.04, k);
    } else if (t < 2.9) {
      /* Stand up and turn to face the viewer */
      const k = smooth((t - 2.0) / 0.9);
      ty = 0.17 * k;
      tx = tuxBase.x - 0.08;
      tyRot = lerp(TUX_YAW - 0.02, 0.1, k);
      tzRot = 0.04;
      txRot = lerp(0.04, 0.08, k);
    } else if (t < 4.6) {
      /* Sorry pose: wings spread, slight bow */
      const sorry = getSorryPose(t);
      ty = 0.17 + Math.sin(t * 1.8) * 0.012;
      tx = tuxBase.x - 0.08;
      tyRot = 0.1 - sorry * 0.06;
      tzRot = 0.04;
      txRot = 0.08 + sorry * 0.16;
    } else if (t < 5.15) {
      /* Bend down and pick the cable back up */
      const k = smooth((t - 4.6) / 0.55);
      ty = lerp(0.17, 0.05, k);
      tx = tuxBase.x - 0.08;
      tyRot = lerp(0.04, TUX_YAW + 0.18, k);
      tzRot = 0.04;
      txRot = lerp(0.24, 0.3, k);
    } else if (t < 5.6) {
      /* Second wind-up */
      ty = 0.05;
      tyRot = TUX_YAW + 0.18;
      tzRot = 0.03;
      txRot = 0.3;
    } else if (t < 6.05) {
      /* Second impact */
      tx = tuxBase.x - 0.13 + Math.sin(t * 104) * 0.02;
      tz = tuxBase.z + Math.sin(t * 88) * 0.012;
      ty = 0.05 + Math.abs(Math.sin(t * 97)) * 0.02;
      tzRot = 0.03 + Math.sin(t * 91) * 0.035;
      tyRot = TUX_YAW + 0.18 + Math.sin(t * 105) * 0.02;
      txRot = 0.3 + Math.sin(t * 99) * 0.03;
    } else if (t < 7.0) {
      /* Recoil, slumping back down */
      const k = easeOut((t - 6.05) / 0.95);
      ty = lerp(0.07, 0.0, k);
      tyRot = lerp(TUX_YAW + 0.2, TUX_YAW + 0.05, k);
      tzRot = lerp(0.06, 0.04, k) + Math.sin(t * 1.7) * 0.008;
      txRot = lerp(0.33, 0.06, k);
      tx = lerp(tuxBase.x - 0.13, tuxBase.x - 0.08, k);
    } else {
      /* Settle back to the idle stance before the loop wraps */
      const k = easeInOut((t - 7.0) / 1.2);
      tx = lerp(tuxBase.x - 0.08, tuxBase.x, k);
      tzRot = lerp(0.04, 0, k);
      tyRot = lerp(TUX_YAW + 0.05, TUX_YAW, k);
      txRot = lerp(0.06, 0, k);
    }
    tuxPivot.position.set(tx, ty, tz);
    tuxPivot.rotation.set(txRot, tyRot, tzRot);
    tuxPivot.updateMatrixWorld(true);

    const wingPose = getWingPose(t);
    if (wingPose.spread > 0.001 || wingPose.lift > 0.001) {
      applyWingPose(wingPose.spread, wingPose.lift);
    }

    tuxShadow.position.x = tx;
    tuxShadow.position.z = tz + 0.02;
    warmPool.position.x = tx + 0.13;

    /* Socket box shake */
    let boxShakeX = 0;
    let boxShakeZ = 0;
    let boxShakeR = 0;
    if (contact) {
      boxShakeX = Math.sin(t * 116) * 0.018;
      boxShakeZ = Math.cos(t * 97) * 0.01;
      boxShakeR = Math.sin(t * 128) * 0.018;
    } else if (t >= 1.6 && t < 1.95) {
      const k = 1 - (t - 1.6) / 0.35;
      boxShakeX = Math.sin(t * 70) * 0.009 * k;
      boxShakeR = Math.sin(t * 82) * 0.01 * k;
    } else if (t >= 5.98 && t < 6.35) {
      const k = 1 - (t - 5.98) / 0.37;
      boxShakeX = Math.sin(t * 70) * 0.009 * k;
      boxShakeR = Math.sin(t * 82) * 0.01 * k;
    }
    boxGroup.position.set(boxBase.x + boxShakeX, 0, boxBase.z + boxShakeZ);
    boxGroup.rotation.set(0, BOX_YAW, boxShakeR);
    boxGroup.updateMatrixWorld(true);
    portAnchor.getWorldPosition(portPos);

    /* Plug motion */
    axis.set(1, 0, 0).applyAxisAngle(new THREE.Vector3(0, 1, 0), BOX_YAW);
    const offset = getPlugOffset(t);
    const droop = getPlugDroop(t);
    const drop = getPlugDrop(t);
    const jx = contact ? Math.sin(t * 124) * 0.012 : 0;
    const jy = contact ? Math.sin(t * 142) * 0.014 : 0;
    plugTarget.copy(portPos).addScaledVector(axis, -(0.5 + PLUG_TRAVEL - offset));
    plugTarget.x += jx + drop.x;
    plugTarget.y += droop + jy + drop.y;
    plugTarget.z += (contact ? Math.cos(t * 118) * 0.008 : 0) + drop.z;
    plugGroup.position.copy(plugTarget);
    plugGroup.rotation.set(
      (contact ? Math.sin(t * 134) * 0.065 : droop * -0.18) + drop.spin * 0.45,
      BOX_YAW + (contact ? Math.sin(t * 111) * 0.05 : 0),
      (contact ? Math.sin(t * 97) * 0.06 : 0) + drop.rot
    );
    plugGroup.updateMatrixWorld(true);

    /* Cable */
    tuxHand.getWorldPosition(cableStart);
    cableEnd.set(-0.27, -0.015, 0).applyMatrix4(plugGroup.matrixWorld);
    const dist = cableStart.distanceTo(cableEnd);
    const slack = clamp01(1.45 - dist * 0.72);
    c1.copy(cableStart).add(new THREE.Vector3(0.22, -0.14 - slack * 0.42, 0.14));
    c2.copy(cableEnd).add(new THREE.Vector3(-0.26, -0.02 - slack * 0.38, 0.1));
    const curve = new THREE.CubicBezierCurve3(cableStart, c1, c2, cableEnd);
    updateCableGeometry(curve);

    /* Lighting, screen and glow */
    const ringHue = clamp01(flash * 0.9);
    portRingMat.emissive.copy(new THREE.Color(0x38bdf8).lerp(new THREE.Color(0xffd166), ringHue));
    portRingMat.color.copy(new THREE.Color(0x7dd3fc).lerp(new THREE.Color(0xfff3c4), ringHue));
    portRingMat.emissiveIntensity = 1.2 + flash * 5.4 + (contact ? Math.abs(Math.sin(t * 60)) * 1.2 : 0);
    pinMat.emissiveIntensity = 2.1 + flash * 4;

    const blink = Math.sin((t * Math.PI * 2) / 0.56) > -0.15 ? 1 : 0.15;
    ledMatRed.emissiveIntensity = 0.5 + blink * 2.1 + flash * 4;
    ledMatAmber.emissiveIntensity = 0.45 + (contact ? 1.7 : 0) + flash * 1.8;
    ledMatGreen.emissiveIntensity = t < 1.22 ? 1.25 : 0.18;

    flashLight.position.copy(portPos);
    flashLight.intensity = flash * 42;
    const flashPulse = 1 + flash * 1.7;
    flashSprite.position.set(portPos.x - 0.02, portPos.y + 0.01, portPos.z + 0.04);
    flashSprite.material.opacity = clamp01(flash * 1.25);
    flashSprite.scale.setScalar(0.35 + flashPulse * 0.95);
    flashSprite.material.rotation = t * 1.3;

    portGlow.position.set(portPos.x, portPos.y, portPos.z + 0.02);
    portGlow.material.opacity = 0.35 + flash * 0.6;
    portGlow.scale.setScalar(1.05 + flash * 0.9);

    socketLight.intensity = 4.2 + flash * 10;
    socketLight.color.copy(new THREE.Color(0x38bdf8).lerp(new THREE.Color(0xffd166), ringHue));
    accentMat.emissiveIntensity = 1.5 + (contact ? Math.abs(Math.sin(t * 50)) * 1.2 : 0);

    const glitch = contact && (Math.floor(t * 42) % 3 === 0 || flash > 0.65);
    if (glitch !== lastGlitch) drawScreen(glitch);
    screenMesh.material.opacity = contact ? 0.82 + Math.abs(Math.sin(t * 80)) * 0.18 : 1;

    plugBulbMat.emissiveIntensity = 1.2 + (contact ? 2.8 : 0) + Math.sin(t * 7) * 0.25;
    plugBodyMat.emissiveIntensity = 0.35 + (contact ? 0.4 : 0);

    /* Question mark */
    let qScale = 0;
    let qOpacity = 0;
    if (t >= 6.2 && t < 7.75) {
      if (t < 6.62) {
        const k = clamp01((t - 6.2) / 0.42);
        qScale = easeOutBack(k);
        qOpacity = clamp01(k * 2.2);
      } else if (t < 7.35) {
        qScale = 1 + Math.sin(t * 6.2) * 0.045;
        qOpacity = 0.95;
      } else {
        const k = 1 - smooth((t - 7.35) / 0.4);
        qScale = 0.75 + 0.25 * k;
        qOpacity = k;
      }
    }
    question.visible = qOpacity > 0.001;
    if (question.visible) {
      question.material.opacity = qOpacity;
      const qx = tx + 0.48 + Math.sin(t * 2.2) * 0.035;
      const qy = 2.12 + Math.sin(t * 3.1) * 0.055;
      question.position.set(qx, qy, tz + 0.26);
      question.scale.setScalar(Math.max(0.001, qScale * 0.62));
      question.material.rotation = Math.sin(t * 2.5) * 0.09;
    }

    /* Apology bubble */
    let sScale = 0;
    let sOpacity = 0;
    if (t >= 3.2 && t < 4.65) {
      if (t < 3.65) {
        const k = clamp01((t - 3.2) / 0.45);
        sScale = easeOutBack(k);
        sOpacity = clamp01(k * 2.4);
      } else if (t < 4.2) {
        sScale = 1 + Math.sin(t * 5.4) * 0.03;
        sOpacity = 0.95;
      } else {
        const k = 1 - smooth((t - 4.2) / 0.45);
        sScale = 0.7 + 0.3 * k;
        sOpacity = k;
      }
    }
    sorryBubble.visible = sOpacity > 0.001;
    if (sorryBubble.visible) {
      sorryBubble.material.opacity = sOpacity;
      sorryBubble.position.set(
        tx + 0.62 + Math.sin(t * 1.9) * 0.04,
        2.78 + Math.sin(t * 2.6) * 0.05,
        tz + 0.42
      );
      sorryBubble.scale.set(sScale * 1.5, sScale * 0.75, 1);
      sorryBubble.material.rotation = Math.sin(t * 2.1) * 0.07;
    }

    /* Bursts and particles */
    if (t < prevT) {
      fired = BURST_TIMES.map(() => false);
      clearParticles();
    }
    for (let i = 0; i < BURST_TIMES.length; i += 1) {
      if (!fired[i] && t >= BURST_TIMES[i]) {
        fired[i] = true;
        spawnBurst(portPos, i === 2 ? 18 : 30, i === 2 ? 0.85 : 1.1);
      }
    }
    updateParticles(dt);
    tuxShadow.material.opacity = 0.72 + Math.min(0.2, flash * 0.2);
    updateArcs(portPos, flash, t);

    /* Dust motion */
    motes.rotation.y = Math.sin(t * 0.22) * 0.045;
    motes.position.y = Math.sin(t * 0.65) * 0.035;
    motes.material.opacity = 0.45 + Math.sin(t * 0.9) * 0.08;

    /* Camera */
    pointerX += (pointerTargetX - pointerX) * Math.min(1, dt * 5);
    pointerY += (pointerTargetY - pointerY) * Math.min(1, dt * 5);
    const shakeX = flash > 0.02 ? Math.sin(t * 167) * 0.016 * flash : 0;
    const shakeY = flash > 0.02 ? Math.cos(t * 193) * 0.012 * flash : 0;
    const idleCam = Math.sin(t * 0.65) * 0.025;
    camera.position.set(
      camBase.x + pointerX * 0.34 + idleCam + shakeX,
      camBase.y + pointerY * 0.16 + Math.sin(t * 0.48) * 0.018 + shakeY,
      getCamZ(t)
    );
    camera.lookAt(camTarget);

    prevT = t;
  };

  /* Resize */
  const resize = () => {
    const width = container.clientWidth || 720;
    const height = container.clientHeight || Math.round((width * 340) / 720);
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
  };
  resize();
  if ('ResizeObserver' in window) {
    new ResizeObserver(resize).observe(container);
  } else {
    window.addEventListener('resize', resize);
  }

  let visible = true;
  if ('IntersectionObserver' in window) {
    const io = new IntersectionObserver(
      (entries) => {
        visible = entries.some((entry) => entry.isIntersecting);
      },
      { threshold: 0.05 }
    );
    io.observe(container);
  }

  /* Freeze mode is useful for deterministic previews and poster capture. */
  if (freezeAt !== null) {
    let t = 0;
    const step = 1 / 60;
    updateScene(0, 0);
    while (t + step < freezeAt) {
      t += step;
      updateScene(t, step);
    }
    if (freezeAt > 0) updateScene(freezeAt, Math.max(0, freezeAt - t));
    renderer.render(scene, camera);
    container.classList.add('is-3d', 'is-frozen');
    container.dataset.tuxReady = '1';
    return;
  }

  updateScene(0, 0);
  renderer.render(scene, camera);
  container.classList.add('is-3d');
  container.dataset.tuxReady = '1';

  const clock = new THREE.Clock();
  simTime = 0;
  const loop = () => {
    requestAnimationFrame(loop);
    const dt = Math.min(clock.getDelta(), 0.05);
    if (!visible || document.hidden) return;
    simTime += dt;
    if (simTime >= LOOP) simTime %= LOOP;
    updateScene(simTime, dt);
    renderer.render(scene, camera);
  };
  requestAnimationFrame(loop);
}

init().catch(() => {
  if (container) container.classList.add('is-fallback');
});
