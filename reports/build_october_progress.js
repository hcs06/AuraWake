const pptxgen = require('pptxgenjs');
const path = require('path');

const pptx = new pptxgen();
pptx.layout = 'LAYOUT_WIDE';
pptx.author = 'AuraWake Project Team';
pptx.subject = 'AuraWake 10月專題進度報告';
pptx.title = 'AuraWake 10月專題進度報告';
pptx.company = 'NKUST';
pptx.lang = 'zh-TW';
pptx.theme = {
  headFontFace: 'Microsoft JhengHei',
  bodyFontFace: 'Microsoft JhengHei',
  lang: 'zh-TW'
};
pptx.defineSlideMaster({
  title: 'AURA_DARK',
  background: { color: '06080D' },
  objects: [
    { rect: { x: 0, y: 0, w: 13.333, h: 0.06, fill: { color: 'FFB54A' }, line: { color: 'FFB54A' } } },
    { text: { text: 'AURAWAKE  ·  10 月專題進度', options: { x: 0.55, y: 7.12, w: 4.6, h: 0.18, fontFace: 'Microsoft JhengHei', fontSize: 8, color: '667081', charSpacing: 1.2, margin: 0 } } },
    { text: { text: 'NKUST', options: { x: 11.9, y: 7.12, w: 0.85, h: 0.18, fontFace: 'Aptos', fontSize: 8, color: '667081', bold: true, align: 'right', margin: 0 } } }
  ],
  slideNumber: { x: 12.82, y: 7.10, color: '667081', fontFace: 'Aptos', fontSize: 8 }
});

const C = {
  bg: '06080D', panel: '10141D', panel2: '141A25', white: 'F4F6FA', muted: '97A0B0',
  gold: 'FFB54A', gold2: 'FFD58A', blue: '6BCBFF', purple: '8A65FF', green: '68D391',
  red: 'FF6B6B', line: '273041', darkGold: '3B2A17'
};
const ST = pptx.ShapeType;
const FONT = 'Microsoft JhengHei';

function text(slide, txt, x, y, w, h, size=18, color=C.white, opts={}) {
  slide.addText(txt, { x, y, w, h, fontFace: FONT, fontSize: size, color, margin: 0,
    breakLine: false, valign: opts.valign || 'mid', align: opts.align || 'left', bold: !!opts.bold,
    charSpacing: opts.charSpacing || 0, fit: 'shrink', ...opts });
}
function rect(slide, x, y, w, h, fill=C.panel, radius=0.16, line=C.line) {
  slide.addShape(radius ? ST.roundRect : ST.rect, { x, y, w, h, rectRadius: radius,
    fill: { color: fill }, line: { color: line, width: 1 } });
}
function line(slide, x1, y1, x2, y2, color=C.line, width=1.5, dash='solid', beginArrowType, endArrowType) {
  slide.addShape(ST.line, { x:x1, y:y1, w:x2-x1, h:y2-y1, line: { color, width, dash, beginArrowType, endArrowType } });
}
function titleBlock(slide, kicker, title, subtitle) {
  text(slide, kicker.toUpperCase(), 0.62, 0.38, 3.2, 0.22, 9, C.gold, { bold:true, charSpacing:1.7 });
  text(slide, title, 0.62, 0.67, 12.0, 0.55, 28, C.white, { bold:true });
  if (subtitle) text(slide, subtitle, 0.64, 1.23, 11.8, 0.35, 12, C.muted);
}
function pill(slide, txt, x, y, w, color=C.gold, fill='171B24') {
  slide.addShape(ST.roundRect, { x, y, w, h:0.32, rectRadius:0.16, fill:{color:fill}, line:{color, transparency:25, width:1} });
  text(slide, txt, x, y+0.01, w, 0.28, 9, color, { bold:true, align:'center' });
}
function dot(slide, x, y, r, color, transparency=0) {
  slide.addShape(ST.ellipse, { x:x-r, y:y-r, w:2*r, h:2*r, fill:{color, transparency}, line:{color, transparency:100} });
}
function note(slide, txt, x, y, w, color=C.muted) {
  text(slide, txt, x, y, w, 0.24, 9, color, { italic:true });
}

// 1. Cover
{
  const s = pptx.addSlide();
  const hero = path.join(__dirname, '..', 'AuraWake_Smart_Mask', 'site', 'public', 'og.png');
  s.addImage({ path: hero, x:0, y:0, w:13.333, h:7.5 });
  s.addShape(ST.rect, { x:0, y:0, w:13.333, h:7.5, fill:{color:'02040A', transparency:28}, line:{transparency:100} });
  s.addShape(ST.rect, { x:0, y:0, w:6.55, h:7.5, fill:{color:'02040A', transparency:10}, line:{transparency:100} });
  pill(s, 'PROJECT UPDATE  ·  2026.10.15', 0.72, 0.63, 2.75, C.blue, '0D1722');
  text(s, 'AuraWake', 0.72, 1.25, 5.3, 0.86, 42, C.white, { bold:true });
  text(s, '10 月專題進度報告', 0.75, 2.13, 5.3, 0.60, 26, C.gold2, { bold:true });
  text(s, '從感測原型，走到可獨立執行的定時喚醒系統', 0.76, 2.84, 5.65, 0.48, 15, 'D7DDE7');
  line(s, 0.76, 3.55, 5.1, 3.55, C.gold, 1.2);
  text(s, '嵌入式與生醫系統實驗室', 0.76, 3.78, 4.0, 0.28, 11, C.muted);
  text(s, '專題學生｜黃晟善・賴奕寰', 0.76, 4.18, 4.0, 0.28, 12, C.white, { bold:true });
  text(s, '指導教授｜林俊宏 教授', 0.76, 4.54, 4.0, 0.28, 11, C.muted);
  text(s, '讓光，溫柔地叫醒你。', 0.76, 6.50, 4.8, 0.35, 14, C.gold2, { charSpacing:1.0 });
}

// 2. Progress overview
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '01 / PROGRESS', '這次，我把原型變成會自己工作的喚醒系統', '進度重點不是功能變多，而是系統開始能「照時間、照狀態、自己完成」。');
  const cards = [
    ['01', '定時喚醒', '設定最終起床時間後，排程儲存在 ESP32-C3。', C.gold],
    ['02', '自然漸亮', '160 顆 LED 依跑燈經過位置逐點累積變亮。', C.blue],
    ['03', '觸控規則', '滑動、單擊、雙擊、三擊、長按各司其職。', C.purple],
    ['04', '安全與連線', '配戴判斷、電流上限與 BLE 斷線狀態都納入。', C.green]
  ];
  cards.forEach((c,i)=>{
    const x=0.68+i*3.12;
    rect(s,x,2.03,2.76,3.42,C.panel,0.18,C.line);
    text(s,c[0],x+0.22,2.27,0.55,0.34,18,c[3],{bold:true});
    line(s,x+0.22,2.76,x+2.52,2.76,c[3],2);
    text(s,c[1],x+0.22,3.08,2.30,0.42,20,C.white,{bold:true});
    text(s,c[2],x+0.22,3.74,2.30,1.12,12,'C3CAD5',{valign:'top',breakLine:true});
    pill(s,'完成',x+0.22,4.95,0.78,c[3]);
  });
  rect(s,0.68,5.80,11.98,0.68,'0C1018',0.16,'223047');
  text(s,'本階段結論',0.92,5.98,1.25,0.25,11,C.gold,{bold:true});
  text(s,'手機負責設定；ESP32-C3 負責準時執行；感測器負責判斷能不能安全點亮。',2.12,5.92,9.95,0.36,14,C.white,{bold:true});
}

// 3. Architecture
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '02 / ARCHITECTURE', '系統架構｜兩個感測器、一個控制核心', '本次架構聚焦最新的紅外線配戴判斷與滑動觸控，並接到喚醒燈效。');
  // Inputs
  rect(s,0.72,2.10,2.45,1.16,'111826',0.18,'2A3F5E');
  pill(s,'INPUT A',0.93,2.28,0.88,C.blue,'142131');
  text(s,'APDS-9930',0.94,2.68,1.95,0.28,16,C.white,{bold:true});
  text(s,'紅外線接近感測',0.94,2.96,1.95,0.24,10,C.muted);
  rect(s,0.72,4.05,2.45,1.16,'161329',0.18,'46347B');
  pill(s,'INPUT B',0.93,4.23,0.88,C.purple,'20183A');
  text(s,'BMS00040',0.94,4.63,1.95,0.28,16,C.white,{bold:true});
  text(s,'8 段電容式滑條',0.94,4.91,1.95,0.24,10,C.muted);
  // Bus
  rect(s,3.78,2.88,2.23,1.58,'11151E',0.18,'38445A');
  text(s,'共享 I²C 匯流排',3.98,3.11,1.83,0.32,14,C.white,{bold:true,align:'center'});
  text(s,'SDA · GPIO 6\nSCL · GPIO 7\n100 kHz',4.00,3.49,1.80,0.72,11,C.blue,{align:'center',valign:'mid'});
  // Core
  rect(s,6.63,2.66,2.34,2.03,'181429',0.20,'6048A0');
  pill(s,'CONTROL',7.25,2.88,1.10,C.purple,'251C3F');
  text(s,'ESP32-C3',6.96,3.35,1.68,0.38,20,C.white,{bold:true,align:'center'});
  text(s,'配戴判斷 · 手勢辨識\n排程 · BLE · 燈效',6.88,3.84,1.84,0.58,10,'CFC7F8',{align:'center'});
  // Outputs/Web
  rect(s,9.74,1.99,2.72,1.30,'10202B',0.18,'2F607B');
  pill(s,'BLE',9.96,2.18,0.65,C.blue,'132C3A');
  text(s,'Chrome Web App',9.97,2.57,2.14,0.28,15,C.white,{bold:true});
  text(s,'時間同步・排程・模式設定',9.97,2.88,2.16,0.22,9,C.muted);
  rect(s,9.74,4.11,2.72,1.30,'2A1D10',0.18,'815622');
  pill(s,'OUTPUT',9.96,4.30,0.92,C.gold,'382514');
  text(s,'160 × WS2812B',9.97,4.69,2.14,0.28,15,C.white,{bold:true});
  text(s,'GPIO 4 · 喚醒與情境燈效',9.97,5.00,2.16,0.22,9,C.muted);
  // Connections
  line(s,3.17,2.68,3.78,3.30,C.blue,2,'solid',undefined,'triangle');
  line(s,3.17,4.63,3.78,4.05,C.purple,2,'solid',undefined,'triangle');
  line(s,6.01,3.67,6.63,3.67,'A8B1C0',2,'solid',undefined,'triangle');
  line(s,8.97,3.25,9.74,2.65,C.blue,2,'solid',undefined,'triangle');
  line(s,8.97,4.02,9.74,4.70,C.gold,2,'solid',undefined,'triangle');
  note(s,'配戴狀態決定燈效與手勢是否允許執行；感測異常超過 1 秒即進入安全關燈。',0.75,6.25,11.6,C.muted);
}

// 4. Scheduled wake
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '03 / SCHEDULE', '定時喚醒｜手機設定一次，眼罩自己執行', '排程儲存在 ESP32-C3；手機不必維持連線，BLE 斷線也不會中止已開始的喚醒。');
  const y=3.55;
  line(s,1.10,y,12.15,y,'3A4559',3);
  const stages=[
    {x:1.35,n:'1',t:'設定最終時間',d:'Web App 寫入時間與時區',c:C.blue},
    {x:4.20,n:'2',t:'提前 35 分鐘',d:'ESP32-C3 啟動喚醒程序',c:C.purple},
    {x:7.10,n:'3',t:'30 分鐘漸亮',d:'每圈約 30 秒，逐點累積',c:C.gold},
    {x:10.15,n:'4',t:'完成後保持',d:'直到關閉或偵測已取下',c:C.green}
  ];
  stages.forEach((p,i)=>{
    dot(s,p.x,y,0.18,p.c);
    dot(s,p.x,y,0.36,p.c,78);
    text(s,p.n,p.x-0.16,y-0.18,0.32,0.34,11,'071019',{bold:true,align:'center'});
    text(s,p.t,p.x-0.82,2.35,1.64,0.42,15,C.white,{bold:true,align:'center'});
    text(s,p.d,p.x-0.95,4.00,1.90,0.72,10,C.muted,{align:'center',valign:'top'});
  });
  rect(s,1.04,5.22,11.13,0.82,'0B1218',0.16,'26455A');
  pill(s,'安全條件',1.28,5.47,0.95,C.blue,'112535');
  text(s,'未配戴時不啟動燈效；若錯過最終喚醒時間，本次排程取消。',2.45,5.39,8.90,0.34,13,C.white,{bold:true});
}

// 5. Light effect
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '04 / LIGHT ENGINE', '自然燈效｜光跑過的位置，才會真正變亮', '這次把「整條瞬間換色」改成逐顆累積，視覺更像光在眼罩內慢慢展開。');
  // LED strip simulation
  const xs=[]; for(let i=0;i<16;i++) xs.push(1.05+i*0.70);
  line(s,1.05,2.55,11.55,2.55,'2B3545',2);
  xs.forEach((x,i)=>{
    const c=i<11 ? (i<4?'7B5630':i<8?'D18B36':'FFD58A') : '242A35';
    dot(s,x,2.55,0.105,c);
    if(i<11) dot(s,x,2.55,0.24,C.gold,82);
  });
  line(s,8.00,2.15,8.72,2.15,C.blue,2,'solid',undefined,'triangle');
  text(s,'跑燈方向',7.15,1.86,2.3,0.25,10,C.blue,{bold:true,align:'center'});
  const feats=[
    ['逐點累積','LED 經過後保留亮度，避免整條同步跳色。',C.gold],
    ['30 秒 / 圈','以固定速度推進，讓漸亮節奏可預測。',C.blue],
    ['150 ms 淡化','模式切換加入短暫過場，減少刺眼突變。',C.purple],
    ['完成後常亮','喚醒完成仍維持照明，直到關閉或取下。',C.green]
  ];
  feats.forEach((f,i)=>{
    const x=0.77+i*3.08;
    rect(s,x,3.43,2.72,1.86,C.panel,0.18,C.line);
    dot(s,x+0.28,3.80,0.08,f[2]);
    text(s,f[0],x+0.48,3.59,1.98,0.38,17,C.white,{bold:true});
    text(s,f[1],x+0.25,4.16,2.20,0.76,10,C.muted,{valign:'top'});
  });
  note(s,'目前使用 RGB WS2812B；若後續對白光品質有更高需求，再評估 RGBW／高演色 LED。',0.79,5.82,11.6,C.gold2);
}

// 6. Slider rules
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '05 / INTERACTION', '滑動觸控｜一條滑條完成 5 種操作', '規則設計重點：同一個手勢只做一件事，並依模式限制，避免誤觸。');
  const rows=[
    ['←  →','左右滑動','亮度 −／＋ 5%','需跨過至少 2 個感測區；與滑動距離無關',C.blue],
    ['1×','單擊','常亮 ↔ 呼吸','僅「情境光」模式生效',C.gold],
    ['2×','雙擊','切換下一組配色','藍／綠／橙黃／冷灰白',C.purple],
    ['3×','三擊','情境光 ↔ 舒適光','喚醒模式進行中忽略',C.green],
    ['1s','長按','開機／關機','本次開機期間記住上一個模式',C.red]
  ];
  rows.forEach((r,i)=>{
    const y=1.83+i*0.90;
    rect(s,0.72,y,11.90,0.70,i%2?'0E131C':'111721',0.12,'242D3C');
    pill(s,r[0],0.94,y+0.18,0.82,r[4],'171C25');
    text(s,r[1],1.98,y+0.12,1.55,0.43,15,C.white,{bold:true});
    text(s,r[2],3.72,y+0.12,2.60,0.43,14,r[4],{bold:true});
    text(s,r[3],6.55,y+0.12,5.62,0.43,11,C.muted);
  });
  rect(s,0.72,6.42,11.90,0.48,'201711',0.12,'5E4321');
  text(s,'待機／未配戴：忽略全部手勢　｜　喚醒中：只保留滑動調亮度與長按關機',0.95,6.52,11.30,0.26,11,C.gold2,{bold:true,align:'center'});
}

// 7. Safety & BLE
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '06 / RELIABILITY', '安全與連線｜先定義失敗時要怎麼關燈', '硬體沒有電流感測器，因此電流數字是軟體估算；保護策略以限制輸出與安全關燈為主。');
  rect(s,0.72,1.82,5.80,4.60,'11151D',0.18,'293244');
  pill(s,'SAFETY',0.98,2.08,0.92,C.gold,'2B2115');
  text(s,'光與電力限制',0.98,2.52,3.6,0.42,20,C.white,{bold:true});
  const safe=[['1200 mA','固定軟體電流上限'],['45%','舒適光最大亮度'],['80%','情境光最大亮度'],['> 1 秒','紅外線異常即待機／關燈']];
  safe.forEach((a,i)=>{
    const y=3.12+i*0.72;
    text(s,a[0],1.02,y,1.30,0.35,18,C.gold2,{bold:true});
    text(s,a[1],2.38,y+0.01,3.48,0.32,12,C.muted);
    line(s,1.01,y+0.46,6.12,y+0.46,'252E3C',1);
  });
  rect(s,6.78,1.82,5.84,4.60,'101621',0.18,'29415B');
  pill(s,'BLE',7.04,2.08,0.70,C.blue,'132838');
  text(s,'連線與狀態同步',7.04,2.52,3.8,0.42,20,C.white,{bold:true});
  const ble=[
    ['手機同步 Unix time＋時區','不使用 Wi-Fi／NTP'],
    ['排程保存在 ESP32-C3','手機可斷線'],
    ['喚醒進行中可重連','流程不被中斷'],
    ['狀態封包約 135 bytes','舊版約 500 bytes']
  ];
  ble.forEach((a,i)=>{
    const y=3.08+i*0.72;
    dot(s,7.14,y+0.17,0.06,C.blue);
    text(s,a[0],7.36,y,3.22,0.30,12,C.white,{bold:true});
    text(s,a[1],10.42,y,1.75,0.30,10,C.muted,{align:'right'});
    line(s,7.10,y+0.45,12.26,y+0.45,'253344',1);
  });
}

// 8. Status & next steps
{
  const s = pptx.addSlide('AURA_DARK');
  titleBlock(s, '07 / NEXT', '目前狀態｜程式功能完成，下一步接上硬體驗證', '自動契約測試 21 / 23 通過；2 項失敗來自舊測試期待與新版設計不一致。');
  // score block
  rect(s,0.72,1.87,3.15,3.65,'131821',0.20,'303A4A');
  text(s,'21',1.06,2.23,1.10,0.92,42,C.green,{bold:true,align:'center'});
  text(s,'／23',2.03,2.55,0.95,0.42,20,C.white,{bold:true});
  text(s,'自動測試通過',1.10,3.20,2.38,0.36,15,C.white,{bold:true,align:'center'});
  line(s,1.15,3.73,3.42,3.73,C.green,5);
  text(s,'2 項需更新測試期待',1.02,4.08,2.55,0.30,11,C.gold2,{bold:true,align:'center'});
  text(s,'BLE 斷線時喚醒持續\n逐顆累積取代整條填色',1.02,4.45,2.55,0.58,10,C.muted,{align:'center'});
  // next steps
  text(s,'下一階段',4.42,1.91,2.2,0.40,20,C.white,{bold:true});
  const steps=[
    ['01','接上實體板測排程','確認提前啟動、斷線重連與錯過喚醒。',C.gold],
    ['02','配戴與溫升測試','觀察亮度、溫度與長時間舒適度。',C.blue],
    ['03','同步兩項自動測試','把舊期待改成目前設計規格。',C.purple],
    ['04','評估白光方案','有需求時改採 RGBW／高演色 LED。',C.green]
  ];
  steps.forEach((a,i)=>{
    const y=2.48+i*0.88;
    pill(s,a[0],4.44,y+0.12,0.58,a[3],'171C25');
    text(s,a[1],5.23,y,2.58,0.38,14,C.white,{bold:true});
    text(s,a[2],7.98,y,4.10,0.38,10,C.muted);
    line(s,5.22,y+0.55,12.18,y+0.55,'25303E',1);
  });
  rect(s,4.42,6.22,7.75,0.48,'201711',0.12,'62451F');
  text(s,'報告重點：現在已能展示完整流程；硬體數據等實測後再補。',4.63,6.31,7.34,0.28,11,C.gold2,{bold:true,align:'center'});
}

pptx.writeFile({ fileName: path.join(__dirname, 'AuraWake_10月專題進度報告_全新設計.pptx') });
