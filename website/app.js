const lang = document.documentElement.lang === 'en' ? 'en' : 'zh';
let mode = document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light';
let release = null, toastTimer;
const demo = lang === 'zh' ? '界面展示均为虚构演示数据' : 'Screens show fictional demo measurements';
const mirrorReady = lang === 'zh' ? '国内高速镜像 · APK 直连下载' : 'China mirror · Direct APK';
const screenNames = lang === 'zh'
  ? {calendar: '今日看板', food: '饮食记录', trend: '变化趋势', ai: 'Poise AI', settings: '个人设置'}
  : {calendar: 'Today dashboard', food: 'Meal tracking', trend: 'Trends', ai: 'Poise AI', settings: 'Your settings'};
const shotOrder = ['calendar', 'food', 'trend', 'ai', 'settings'];
let lightboxIndex = 0, lastTrigger = null, touchStartX = null;

function shot(page) {
  return `/assets/${page}${lang === 'en' ? '-en' : ''}${mode === 'dark' ? '-dark' : ''}.webp?v=0.9.12-5`;
}
function render() {
  document.querySelectorAll('[data-shot]').forEach(img => {
    img.src = shot(img.dataset.shot);
    img.alt = `Poise ${screenNames[img.dataset.shot]} — ${demo}`;
  });
  document.getElementById('heroShot').src = shot('calendar');
  updateThemeControls();
  if (typeof updateLightbox === 'function' && document.getElementById('lightbox')?.classList.contains('open')) {
    updateLightbox();
  }
  if (release?.mirror) document.getElementById('mirrorHint').textContent = mirrorReady;
}
const systemTheme=matchMedia('(prefers-color-scheme: dark)');
function updateThemeControls(){
 document.documentElement.dataset.theme=mode;
 document.querySelector('meta[name="theme-color"]').content=mode==='dark'?'#111316':'#f3f5f7';
 const button=document.getElementById('themeToggle');
 const label=lang==='zh'?(mode==='dark'?'切换到浅色':'切换到深色'):(mode==='dark'?'Switch to light mode':'Switch to dark mode');
 button.setAttribute('aria-label',label);button.title=label;button.setAttribute('aria-pressed',String(mode==='dark'));
 button.firstElementChild.innerHTML=mode==='dark'?'<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/></svg>':'<svg viewBox="0 0 24 24"><path d="M21 13a9 9 0 0 1-10-10A9 9 0 1 0 21 13Z"/></svg>';
 document.querySelectorAll('[data-mode]').forEach(b=>{const active=b.dataset.mode===mode;b.classList.toggle('selected',active);b.setAttribute('aria-pressed',String(active));});
 document.querySelectorAll('[data-demo-link]').forEach(a=>{a.href=`/demo/?demo=1&lang=${lang}&theme=${mode}`;});
}
function setTheme(next,persist=true){mode=next;if(persist){try{localStorage.setItem('poise-site-theme',mode);}catch{}}render();}
document.getElementById('themeToggle').addEventListener('click',()=>setTheme(mode==='dark'?'light':'dark'));
document.querySelectorAll('[data-mode]').forEach(button=>button.addEventListener('click',()=>setTheme(button.dataset.mode)));
systemTheme.addEventListener('change',e=>{let explicit=false;try{explicit=['light','dark'].includes(localStorage.getItem('poise-site-theme'));}catch{}if(!explicit)setTheme(e.matches?'dark':'light',false);});
function toast(text){const el=document.getElementById('toast');el.textContent=text;el.classList.add('visible');clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.classList.remove('visible'),2600);}
document.getElementById('checksum').addEventListener('click',async()=>{if(!release)return;try{await navigator.clipboard.writeText(release.sha256);toast(lang==='zh'?'SHA-256 校验值已复制':'SHA-256 checksum copied');}catch{window.prompt('SHA-256',release.sha256);}});
fetch('/release.json?t='+Date.now(),{cache:'no-store'}).then(r=>{if(!r.ok)throw Error('Release data unavailable');return r.json();}).then(data=>{release=data;document.getElementById('version').textContent='v'+data.version;document.getElementById('fileSize').textContent=data.size;document.getElementById('releaseNotes').href='https://github.com/FinnWang-CN/Poise/releases/tag/v'+data.version;const github=new URL(data.github);if(github.protocol==='https:'&&github.hostname==='github.com')document.getElementById('githubDownload').href=github.href;if(data.mirror){const u=new URL(data.mirror);if(u.protocol==='https:'){const a=document.getElementById('mirrorDownload');const isApk=u.pathname.endsWith('.apk');a.href=u.href;a.classList.remove('disabled');a.removeAttribute('aria-disabled');if(isApk){a.removeAttribute('target');a.removeAttribute('rel');}else{a.target='_blank';a.rel='noopener';}const arrow=a.querySelector('span:last-child');if(arrow)arrow.textContent=isApk?'↓':'↗';}}const iosGh=document.getElementById('iosGithubDownload');if(iosGh&&data.iosGithub){try{const iu=new URL(data.iosGithub);if(iu.protocol==='https:'&&iu.hostname==='github.com'){iosGh.href=iu.href;const ar=iosGh.querySelector('span:last-child');if(ar)ar.textContent=iu.pathname.endsWith('.ipa')?'↓':'↗';}}catch{}}const iosMr=document.getElementById('iosMirrorDownload');if(iosMr&&data.iosMirror){try{const mu=new URL(data.iosMirror);if(mu.protocol==='https:'){const isIpa=mu.pathname.endsWith('.ipa');iosMr.href=mu.href;if(isIpa){iosMr.removeAttribute('target');iosMr.removeAttribute('rel');}else{iosMr.target='_blank';iosMr.rel='noopener';}const ar=iosMr.querySelector('span:last-child');if(ar)ar.textContent=isIpa?'↓':'↗';}}catch{}}const iosSz=document.getElementById('iosFileSize');if(iosSz&&data.iosSize)iosSz.textContent=data.iosSize;render();}).catch(()=>toast(lang==='zh'?'下载信息加载失败，请刷新重试':'Could not load download details. Please refresh.'));
render();

const lightbox = document.createElement('div');
lightbox.id = 'lightbox';
lightbox.className = 'lightbox';
lightbox.setAttribute('role', 'dialog');
lightbox.setAttribute('aria-modal', 'true');
lightbox.setAttribute('aria-hidden', 'true');
lightbox.innerHTML = `<button type="button" class="lightbox-close" aria-label="${lang === 'zh' ? '关闭预览' : 'Close preview'}">×</button><button type="button" class="lightbox-nav prev" aria-label="${lang === 'zh' ? '上一张' : 'Previous'}">‹</button><div class="lightbox-stage"><div class="lightbox-frame"><img id="lightboxImg" alt=""></div><div class="lightbox-meta"><span id="lightboxCount"></span><strong id="lightboxTitle"></strong><small id="lightboxDesc"></small></div></div><button type="button" class="lightbox-nav next" aria-label="${lang === 'zh' ? '下一张' : 'Next'}">›</button>`;
document.body.appendChild(lightbox);
const lightboxImg = lightbox.querySelector('#lightboxImg');
const lightboxCount = lightbox.querySelector('#lightboxCount');
const lightboxTitle = lightbox.querySelector('#lightboxTitle');
const lightboxDesc = lightbox.querySelector('#lightboxDesc');
const lightboxClose = lightbox.querySelector('.lightbox-close');
function updateLightbox() {
  const page = shotOrder[lightboxIndex] || shotOrder[0];
  lightboxImg.src = shot(page);
  lightboxImg.alt = `Poise ${screenNames[page]} — ${demo}`;
  lightboxCount.textContent = `${String(lightboxIndex + 1).padStart(2, '0')} / ${String(shotOrder.length).padStart(2, '0')}`;
  lightboxTitle.textContent = screenNames[page] || '';
  const desc = document.querySelector(`[data-shot="${page}"]`)?.closest('figure')?.querySelector('figcaption small')?.textContent || '';
  lightboxDesc.textContent = desc;
}
function openLightbox(page, triggerEl) {
  const idx = shotOrder.indexOf(page);
  lightboxIndex = idx >= 0 ? idx : 0;
  lastTrigger = triggerEl || document.activeElement;
  updateLightbox();
  lightbox.classList.add('open');
  lightbox.setAttribute('aria-hidden', 'false');
  document.body.style.overflow = 'hidden';
  lightboxClose.focus({preventScroll: true});
}
function closeLightbox() {
  if (!lightbox.classList.contains('open')) return;
  lightbox.classList.remove('open');
  lightbox.setAttribute('aria-hidden', 'true');
  document.body.style.overflow = '';
  if (lastTrigger && typeof lastTrigger.focus === 'function') lastTrigger.focus({preventScroll: true});
}
function stepLightbox(delta) {
  lightboxIndex = (lightboxIndex + delta + shotOrder.length) % shotOrder.length;
  updateLightbox();
}
document.querySelectorAll('.screen-frame').forEach(frame => {
  const img = frame.querySelector('img[data-shot]');
  if (!img) return;
  const page = img.dataset.shot;
  frame.setAttribute('tabindex', '0');
  frame.setAttribute('role', 'button');
  frame.setAttribute('aria-label', lang === 'zh' ? `放大查看：${screenNames[page]}` : `Zoom: ${screenNames[page]}`);
  frame.addEventListener('click', () => openLightbox(page, frame));
  frame.addEventListener('keydown', e => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      openLightbox(page, frame);
    }
  });
});
const heroPhone = document.querySelector('.hero-phone');
const heroShot = document.getElementById('heroShot');
if (heroPhone && heroShot) {
  heroPhone.setAttribute('tabindex', '0');
  heroPhone.setAttribute('role', 'button');
  heroPhone.setAttribute('aria-label', lang === 'zh' ? `放大查看：${screenNames.calendar}` : `Zoom: ${screenNames.calendar}`);
  heroPhone.addEventListener('click', () => openLightbox('calendar', heroPhone));
  heroPhone.addEventListener('keydown', e => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      openLightbox('calendar', heroPhone);
    }
  });
}
lightboxClose.addEventListener('click', closeLightbox);
lightbox.querySelector('.lightbox-nav.prev').addEventListener('click', () => stepLightbox(-1));
lightbox.querySelector('.lightbox-nav.next').addEventListener('click', () => stepLightbox(1));
lightbox.addEventListener('click', e => {
  if (e.target === lightbox) closeLightbox();
});
lightbox.addEventListener('touchstart', e => {
  touchStartX = e.changedTouches[0]?.clientX ?? null;
}, {passive: true});
lightbox.addEventListener('touchend', e => {
  if (touchStartX === null) return;
  const dx = (e.changedTouches[0]?.clientX ?? touchStartX) - touchStartX;
  touchStartX = null;
  if (Math.abs(dx) > 45) stepLightbox(dx < 0 ? 1 : -1);
}, {passive: true});
document.addEventListener('keydown', e => {
  if (!lightbox.classList.contains('open')) return;
  if (e.key === 'Escape') closeLightbox();
  else if (e.key === 'ArrowLeft') stepLightbox(-1);
  else if (e.key === 'ArrowRight') stepLightbox(1);
});
