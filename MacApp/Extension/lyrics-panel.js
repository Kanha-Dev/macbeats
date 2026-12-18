(() => {
  "use strict";
  const sendHostMessage = message => globalThis.macBeatsSafariTransport
    ? globalThis.macBeatsSafariTransport.sendMessage(message) : chrome.runtime.sendMessage(message);
  if (globalThis.macBeatsLyricsPanel) return;
  const protocol = globalThis.MacBeatsLyricsProtocol;
  const selector = 'ytmusic-tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"], #tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"]';
  const rootID = "mac-beats-lyrics-root";
  let playback = null, publication = null, mode = "macBeats", pendingMode = null, pendingStyle = null;
  let lyricTextMode = "original", pendingTextMode = null, textModeButton = null, readingLabel = null;
  let visualStyle = "Simple", styleSelect = null, stage = null, flatWords = [], lineIndexes = [], stageNodes = new Map(), stageEdges = [], stageKey = "", stagePresentationKey = "";
  let lineLayoutCache = null, measureContext;
  let restHandoff = null, lastPresentationKind = "", handoffIdentity = "", lastPresentationSample = null;
  let resizeObserver = null, layoutFrame = 0;
  let panelWidth = 0, panelHeight = 0;
  const textMeasurements=new Map();
  let ballPhase=0,ballVelocity=0,ballStamp=0,ballIdentity="";
  let container = null, host = null, shadow = null, scroller = null, badge = null, message = null, sourceLabel = null, footNote = null;
  let buttons = [], lineNodes = [], wordNodes = [], renderKey = "", activeLine = -1, activeWord = -1;
  let frame = 0, userScrolledAt = -Infinity, discoveryPending = false, lastRequested = -Infinity;
  let modeError = "";
  const expressiveStyles = new Set(["Punk Rocker","Blue Lock","Fullmetal Alchemist","Spider-Verse","Michael Jackson"]);
  const composedStyles=new Set(["Spotlight","Blue Lock","Spider-Verse","Haikyuu","Naruto","Fullmetal Alchemist"]);
  const compositionPass = () => publication?.compositionIteration || 3;
  const stylePass = () => publication?.styleRefinement || 10;
  const scenePass = () => publication?.sceneRefinement || 10;
  const wordArtPass = () => publication?.wordArtRefinement || 10;
  const wordArtStyles = new Set(["Divide Ink","Punk Rocker","Sunflower"]);
  const wordArtImages=new Map();let wordArtBuilds=0;
  const sceneStyles = new Set(["Naruto","Fullmetal Alchemist","Divide Ink","Michael Jackson","Sharks"]);
  let actorPhase=0,actorStamp=0,actorIdentity="",actorBuilds=0;
  const actorImages=new Map();
  const punkHeights = [1.22,.82,1.10,1.36,.94,1.18];
  const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
  // Original static brush mask: a solid ink core and horizontal bristles with
  // varied end lengths. Only the paint pseudoelement is masked; glyphs stay crisp.
  const brushMask = "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 220 44" preserveAspectRatio="none"><path fill="white" d="M18 5L201 6L202 37L17 38Z"/>'
    + Array.from({length:27},(_,i)=>{const y=2+i*1.5,left=2+Math.abs(Math.sin(i*3.7))*17,right=199+Math.abs(Math.cos(i*2.3))*19;return `<path d="M${left.toFixed(2)} ${y}H${right.toFixed(2)}" stroke="white" stroke-width="${i%4===0?1.8:.8}" opacity="${i%3===0?.65:.96}"/>`;}).join("")+'</svg>');
  // Original, recognizable line-art motifs. No film frames, series seals,
  // portraits, logos, or external image resources are used.
  const themeImage = body => 'url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 400" fill="none" stroke-linecap="round" stroke-linejoin="round">'+body+'</svg>')+'")';
  const themeImages = Object.freeze({
    "Spider-Verse":themeImage('<g stroke="#92d8ed" stroke-width="1.5" opacity=".65"><path d="M0 0L160 155M0 0L180 65M0 0L62 182M22 0Q22 22 0 22M58 0Q58 58 0 58M100 0Q100 100 0 100M150 0Q150 150 0 150"/><path d="M500 0V48M185 82Q300 12 414 56" stroke-dasharray="3 7"/></g><g stroke="#e1d9d9" stroke-width="2"><ellipse cx="500" cy="69" rx="9" ry="13" fill="#172233"/><ellipse cx="500" cy="51" rx="6" ry="6" fill="#172233"/><path d="M493 55L477 43L466 27M492 61L473 57L458 44M492 68L473 75L458 70M493 75L479 88L472 105M507 55L523 43L534 27M508 61L527 57L542 44M508 68L527 75L542 70M507 75L521 88L528 105"/></g><g stroke="#dd587b" opacity=".6"><path d="M565 233L538 252M571 262L550 269M555 294L532 291M455 347L478 324"/><path d="M520 192L505 219L523 220L501 246"/></g>'),
    "Michael Jackson":themeImage('<path d="M300 4L149 397H451Z" fill="#ead4a5" opacity=".055"/><g stroke="#ead3a1" stroke-width="2"><ellipse cx="91" cy="72" rx="43" ry="6"/><path d="M62 68L68 39Q79 31 92 40Q109 29 119 40L123 69M68 57L119 58"/><path d="M489 90L477 77Q473 71 479 67L489 71L482 43Q481 35 487 36L496 58L493 29Q494 21 499 27L504 54L506 25Q510 20 512 28L513 57L521 35Q526 32 526 39L521 75Q519 90 507 96Z"/><path d="M405 324Q420 314 430 319L437 336L466 340Q483 340 487 351L441 355L423 349L415 351L411 341Z" fill="#ead3a1" opacity=".45"/><path d="M102 343H321M130 349H146M181 349H197M232 349H248M283 349H299" opacity=".55"/></g><g fill="#f3dfae"><path d="M191 61L194 68L201 71L194 74L191 81L188 74L181 71L188 68Z"/><path d="M365 83L367 88L372 90L367 92L365 97L363 92L358 90L363 88Z"/><path d="M550 174L552 179L557 181L552 183L550 188L548 183L543 181L548 179Z"/></g>'),
    "Blue Lock":themeImage('<g stroke="#46c8ff" stroke-width="2" opacity=".7"><path d="M28 94H79V76Q94 57 105 77V94H144V133H128Q110 145 128 158H144V199H105V179Q92 160 79 179V199H28Z"/><path d="M393 28L449 49L467 30L498 72L538 60L573 116M24 307L87 281L131 310L167 283M410 357L448 329L507 349L572 313"/><circle cx="492" cy="270" r="43"/><path d="M492 249L514 265L505 290H479L470 265ZM492 249V228M514 265L533 254M505 290L516 305M479 290L465 306M470 265L453 253"/></g><g fill="#36b4ff" opacity=".5"><path d="M552 138L581 124L564 177Z"/><path d="M177 44L208 28L191 73Z"/><path d="M254 350L279 332L266 375Z"/></g>'),
    "Fullmetal Alchemist":themeImage('<g stroke="#d7b37b" opacity=".66"><circle cx="92" cy="240" r="137" stroke-width="1.8"/><circle cx="92" cy="240" r="124"/><circle cx="92" cy="240" r="105" stroke-dasharray="2 8"/><path d="M92 121L195 299H-11ZM-15 178H197L92 361Z"/><path d="M49 149L51 164M92 132V148M135 149L133 164M182 203L165 208M186 251L169 249M144 324L134 309M40 324L50 309M-4 251L13 249"/></g><g stroke="#c7b291" stroke-width="2"><ellipse cx="402" cy="41" rx="8" ry="15" transform="rotate(-24 402 41)"/><ellipse cx="414" cy="62" rx="8" ry="15" transform="rotate(-24 414 62)"/><ellipse cx="426" cy="83" rx="8" ry="15" transform="rotate(-24 426 83)"/><path d="M435 284L440 265L444 284L461 289L443 293L439 309L435 293L419 289Z" stroke="#eea04e"/><path d="M470 259L475 248M486 297L500 302M423 322L416 331M333 351H539"/></g>'),
    "Naruto":themeImage('<g stroke="#e8a064" stroke-width="2" opacity=".75"><path d="M122 56C170 26 185 106 137 122C90 137 69 76 108 65C140 56 151 97 125 101C109 104 108 85 119 84"/><path d="M470 48L507 103L492 126L454 71ZM487 119L501 142M496 136L480 148M500 143L512 163"/><circle cx="516" cy="170" r="9"/><path d="M42 270L93 278L79 358L29 349Z" fill="#b88b6140"/><path d="M58 287L73 290M51 300L78 306M48 314L70 319M45 328L64 331"/><path d="M174 340Q300 286 422 324M192 355Q313 306 408 338" opacity=".5"/></g><g fill="#c88553" opacity=".7"><path d="M540 253L548 279L574 287L548 295L540 321L532 295L506 287L532 279Z"/></g>'),
    "Haikyuu":themeImage('<g stroke="#e7bd83" stroke-width="2" opacity=".76"><circle cx="494" cy="283" r="43"/><path d="M474 246Q516 258 528 303M453 278Q494 261 516 247M467 317Q479 281 535 282"/><path d="M118 112Q389 -23 488 232" stroke-dasharray="7 8"/><path d="M29 259H153V345H29ZM29 280H153M29 302H153M29 324H153M50 259V345M73 259V345M97 259V345M122 259V345" opacity=".42"/><path d="M212 329Q183 291 218 252Q246 292 212 329ZM212 327L218 264M216 292L200 280M215 307L230 290"/><path d="M174 376L235 343H427L489 376ZM300 345V375" opacity=".6"/></g>'),
  });
  const expressiveImages = {
    "Michael Jackson": [
      '<path d="M10 25H90V75H10ZM16 31H84V69H16"/><circle cx="20" cy="20" r="2"/><circle cx="40" cy="20" r="2"/><circle cx="60" cy="20" r="2"/><circle cx="80" cy="20" r="2"/>',
      '<path d="M12 5Q45 35 22 95M25 5Q56 35 35 95M88 5Q55 35 78 95M75 5Q44 35 65 95"/>',
      '<path d="M50 5L15 90H85Z"/><ellipse cx="50" cy="90" rx="35" ry="5"/>',
      '<path d="M15 5H85V95H15ZM15 24H85M15 76H85M22 11V18M40 11V18M60 11V18M78 11V18M22 82V89M40 82V89M60 82V89M78 82V89"/>',
      '<path d="M50 5L61 36L94 38L68 59L77 92L50 73L23 92L32 59L6 38L39 36Z"/><circle cx="50" cy="50" r="44"/>',
      '<path d="M7 95V40Q7 7 50 7Q93 7 93 40V95M15 95V40Q15 16 50 16Q85 16 85 40V95M7 85H93"/>'
    ],
    "Punk Rocker": [
      '<path d="M54 5L22 53L48 49L38 96L88 37L60 43Z"/>',
      '<path d="M10 26L90 74M10 74L90 26M22 16L18 35M37 25L33 44M52 34L48 53M67 43L63 62M82 52L78 71"/>',
      '<circle cx="50" cy="50" r="29"/><circle cx="50" cy="50" r="7"/><path d="M21 50H36M64 50H79M50 21V36M50 64V79"/>',
      '<path d="M5 24L88 15L96 69L68 89L12 78ZM68 89L68 65L96 69M23 39L73 32M26 55L61 50"/>',
      '<path d="M5 25Q35 5 92 27M8 43Q62 23 90 48M12 63Q55 45 88 70M20 82Q48 60 75 88"/>',
      '<path d="M50 0L61 34L91 19L74 44L100 58L66 63L73 99L48 72L18 95L30 62L0 43L35 39Z"/>'
    ],
    "Blue Lock": [
      '<circle cx="50" cy="50" r="39"/><path d="M50 30L71 45L63 69H37L29 45ZM50 30V11M71 45L88 38M63 69L74 82M37 69L25 82M29 45L12 38"/>',
      '<path d="M8 15H37V26Q50 44 63 26V15H92V44H79Q62 56 79 69H92V94H63V82Q50 63 37 82V94H8V69H21Q39 56 21 44H8Z"/>',
      '<path d="M10 92L26 8H75L92 92ZM18 64H84M24 32H78M50 8V92"/><ellipse cx="50" cy="50" rx="13" ry="18"/>',
      '<path d="M5 84L24 52L14 48L47 4L42 37L61 24L55 58L87 35L69 76L96 67L80 96"/>',
      '<path d="M4 84Q41 -15 96 19" stroke-dasharray="4 5"/><path d="M77 13L96 19L86 35"/>',
      '<path d="M2 50Q50 7 98 50Q50 93 2 50Z"/><circle cx="50" cy="50" r="19"/><circle cx="50" cy="50" r="7"/>'
    ],
    "Fullmetal Alchemist": [
      '<circle cx="50" cy="50" r="46"/><circle cx="50" cy="50" r="37"/><circle cx="50" cy="50" r="43" stroke-dasharray="2 5"/><path d="M50 12L82 69H18ZM50 88L18 31H82Z"/>',
      '<ellipse cx="25" cy="20" rx="10" ry="18" transform="rotate(-30 25 20)"/><ellipse cx="44" cy="47" rx="10" ry="18" transform="rotate(-30 44 47)"/><ellipse cx="63" cy="74" rx="10" ry="18" transform="rotate(-30 63 74)"/>',
      '<path d="M38 4H62L67 15L80 12L91 28L85 40L98 44V64L84 69L88 81L73 93L60 87L55 99H35L30 86L17 90L5 75L13 62L1 56V36L16 32L12 20L27 8L39 15Z"/><circle cx="50" cy="50" r="24"/>',
      '<path d="M50 3L57 38L90 50L57 58L50 95L42 59L7 50L42 41ZM4 17L17 25M80 80L97 91M6 80L21 68M80 20L94 9"/>',
      '<circle cx="50" cy="50" r="39" stroke-dasharray="12 5 2 5"/><path d="M50 4V24M42 13H58M50 76V96M42 87H58M4 50H24M13 42V58M76 50H96M87 42V58"/>',
      '<path d="M8 19L29 6L92 79L70 94ZM28 9L20 28M70 72L88 79M30 36L38 28M46 54L54 46M61 72L69 64"/>'
    ],
    "Spider-Verse": [
      '<path d="M50 0V27M43 39L25 23L10 9M42 47L19 40L4 26M42 57L18 63L2 54M44 65L27 81L20 97M57 39L75 23L90 9M58 47L81 40L96 26M58 57L82 63L98 54M56 65L73 81L80 97"/><ellipse cx="50" cy="56" rx="12" ry="18"/><circle cx="50" cy="36" r="8"/>',
      '<path d="M95 4Q28 14 12 91M12 91L8 72M12 91L32 82M34 35L68 42M24 55L56 64"/>',
      '<g fill="currentColor">'+Array.from({length:25},(_,i)=>`<circle cx="${10+i%5*18}" cy="${10+Math.floor(i/5)*18}" r="${1+i%4}"/>`).join("")+'</g>',
      '<path d="M50 2L57 35L87 15L69 43L100 53L67 60L85 91L56 73L46 100L40 68L9 88L28 57L0 42L35 39Z"/>',
      '<path d="M4 94V42H18V16H34V65H43V29H60V4H77V52H95V94ZM9 57H16M22 34H30M65 24H72M65 39H72M81 69H90M49 49H55"/>',
      '<path d="M50 3L91 27V73L50 97L9 73V27ZM50 18L78 34V66L50 82L22 66V34Z"/><path d="M50 3V18M91 27L78 34M91 73L78 66M50 97V82M9 73L22 66M9 27L22 34"/>'
    ]
  };
  const expressiveImage = (style,index) => 'url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" color="'+(style==="Blue Lock"?'#4fcaff':style==="Fullmetal Alchemist"?'#e6b57a':style==="Punk Rocker"?'#f2ce64':'#e5a3bc')+'" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round">'+expressiveImages[style][index]+'</svg>')+'")';
  const stageMask=body=>'url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 1000" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'+body+'</svg>')+'")';
  const dots=(count,y)=>Array.from({length:count},(_,i)=>`<circle cx="${192+i*48}" cy="${y}" r="4" fill="white"/>`).join("");
  const stageDirections={
    "Spider-Verse":[
      '<path d="M160 340L1408 320L1456 650L192 680Z"/>',
      '<path d="M208 120H1392V260H208ZM208 740H1392V880H208Z"/>',
      Array.from({length:40},(_,i)=>`<circle cx="${208+i%8*18}" cy="${360+Math.floor(i/8)*26}" r="${1.5+i%3}" fill="white"/>`).join(""),
      '<path d="M128 290H1472M128 710H1472"/>',
      '<path d="M240 90L256 60M266 90L282 60M292 90L308 60M318 90L334 60M344 90L360 60"/>',
      '<path d="M1408 180Q1632 520 1088 500" stroke-dasharray="6 10"/>',
      '<path d="M1408 320L1360 360L1440 370Z"/>',
      Array.from({length:12},(_,i)=>{const a=i/12*Math.PI*2;return `<path d="M${800+Math.cos(a)*592} ${500+Math.sin(a)*180}L${800+Math.cos(a)*640} ${500+Math.sin(a)*220}"/>`;}).join(""),
      '<path d="M192 685L1424 705M160 315L1392 295"/>'
    ],
    "Blue Lock":[
      '<circle cx="800" cy="500" r="320"/><path d="M800 350L970 470L905 665H695L630 470ZM800 350V180M970 470L1100 410M905 665L1010 770M695 665L580 770M630 470L490 410"/>',
      '<path d="M480 580L510 240L750 290Q1100 290 1150 580L460 620Z"/>',
      '<path d="M288 870Q800 450 1312 870" stroke-dasharray="5 12"/>',
      '<path d="M192 670H1408V920H192ZM192 800H320V900H192M1280 800H1408V900H1280"/>',
      Array.from({length:6},(_,i)=>`<path d="M${272+i*208} 230H${368+i*208}V265H${272+i*208}Z"/>`).join(""),
      Array.from({length:8},(_,i)=>`<path d="M${240+i*160} 600L${272+i*160} 560"/>`).join(""),
      Array.from({length:8},(_,i)=>`<circle cx="${320+i*136}" cy="640" r="4"/>`).join(""),
      '<path d="M272 310L672 290M928 290L1328 310"/>',
      '<ellipse cx="800" cy="900" rx="48" ry="10"/>'
    ],
    "Fullmetal Alchemist":[
      '<circle cx="800" cy="500" r="240"/>',
      '<path d="M304 370H376V440H304ZM1216 370H1288V440H1216ZM304 570H376V640H304ZM1216 570H1288V640H1216"/>',
      '<path d="M400 430H1200M400 570H1200"/>',
      Array.from({length:16},(_,i)=>{const a=i/16*Math.PI*2,x=800+Math.cos(a)*432,y=500+Math.sin(a)*280;return `<path d="M${x-9} ${y-9}L${x+9} ${y+9}M${x-9} ${y+4}H${x+10}"/>`;}).join(""),
      '<path d="M384 610H1216" stroke-dasharray="4 15"/>',
      '<path d="M800 280L1104 390L1104 610L800 720L496 610L496 390Z"/>',
      '<circle cx="800" cy="500" r="320" stroke-dasharray="3 12 15 8"/>',
      Array.from({length:12},(_,i)=>{const a=i/12*Math.PI*2;return `<path d="M${800+Math.cos(a)*496} ${500+Math.sin(a)*300}L${800+Math.cos(a)*544} ${500+Math.sin(a)*340}"/>`;}).join(""),
      Array.from({length:18},(_,i)=>`<circle cx="${320+i*58}" cy="${650+Math.sin(i*3.4)*15}" r="${1+i%3*.3}" fill="white"/>`).join("")
    ],
    "Michael Jackson":[
      '<path d="M160 220H1440V780H160ZM184 235H1416V765H184Z"/>',
      dots(26,200)+dots(26,800),
      '<path d="M128 160H224L192 820L128 880ZM1376 160H1472V880L1408 820Z"/><path d="M150 180V820M172 180V820M194 180V820M1400 180V820M1422 180V820M1444 180V820"/>',
      '<path d="M128 850L592 220H1040ZM1472 850L560 220H1008Z"/>',
      '<ellipse cx="800" cy="790" rx="480" ry="50"/>',
      Array.from({length:12},(_,i)=>`<path d="M96 ${170+i*55}H116V${192+i*55}H96ZM1488 ${170+i*55}H1508V${192+i*55}H1488Z"/>`).join(""),
      '<path d="M800 80L813 110L846 112L820 135L829 168L800 150L770 168L780 135L754 112L787 110Z"/>',
      '<path d="M368 700H1232"/>',
      '<path d="M160 180Q800 30 1440 180M256 900H1344"/>'
    ]
  };
  // Original small vector actors. Their geometry is built once per style/pass;
  // only transforms/opacity change during playback. Nothing covers the lyric band.
  const loopBodies={
    "Naruto":[
      '<path d="M50 4L59 39L94 50L59 59L50 96L41 59L6 50L41 41Z"/><circle cx="50" cy="50" r="10"/>',
      '<path d="M20 77C-5 24 80 2 83 40C86 73 36 79 35 48C34 28 64 24 65 43C66 57 47 61 47 48"/>',
      '<path d="M20 10H80V90H20ZM13 10H87M13 90H87M30 32H70M30 45H62M30 58H72M30 71H55"/>',
      '<circle cx="50" cy="50" r="39" stroke-dasharray="9 7"/><circle cx="50" cy="50" r="29"/><path d="M30 50Q50 20 70 50Q50 80 30 50Z"/>',
      '<path d="M5 35L66 25M13 50L96 39M5 65L77 55M23 80L88 70"/>',
      '<path d="M18 5L22 95M38 8L35 92M53 5L57 95M72 8L69 92M89 5L86 95" stroke-dasharray="1 9"/>',
      '<path d="M50 93Q12 64 32 25Q36 52 49 48Q37 22 64 3Q53 31 77 51Q93 75 50 93Z"/>',
      '<path d="M5 83Q50 9 95 38M8 95Q53 22 92 51"/><path d="M13 13L27 27M76 76L90 90"/>'
    ],
    "Fullmetal Alchemist":[
      '<circle cx="50" cy="50" r="44"/><circle cx="50" cy="50" r="35"/><path d="M50 8V23M50 77V92M8 50H23M77 50H92"/>',
      '<circle cx="50" cy="50" r="44" stroke-dasharray="12 4 2 4"/><circle cx="50" cy="50" r="27" stroke-dasharray="4 7"/>',
      '<path d="M50 8L87 73H13ZM50 92L13 27H87Z"/><circle cx="50" cy="50" r="14"/>',
      '<path d="M15 23V77M15 50H36M46 22L66 50L46 78M66 50H86M77 20L85 30M76 72L86 82"/>',
      '<path d="M6 6H33V20H20V33H6ZM67 6H94V33H80V20H67ZM6 67H20V80H33V94H6ZM80 67H94V94H67V80H80Z"/>',
      '<path d="M42 3H58L62 16L75 12L88 25L84 38L97 42V58L84 62L88 75L75 88L62 84L58 97H42L38 84L25 88L12 75L16 62L3 58V42L16 38L12 25L25 12L38 16Z"/><circle cx="50" cy="50" r="23"/>',
      '<path d="M5 70L25 55L33 70L49 20L58 65L73 46L95 60M49 7V13M3 35L13 39M82 91L87 78"/>',
      '<path d="M50 0V20M43 16Q31 26 43 36Q58 43 59 55Q57 67 45 67Q31 70 41 82Q52 94 61 81"/><path d="M35 83L50 75L66 83V95H35Z"/>'
    ],
    "Divide Ink":[
      '<path d="M7 22L94 19M3 33L88 30M11 43L97 40M5 54L93 51M9 64L86 62M6 75L91 73" stroke-width="4"/>',
      '<path d="M3 15L97 10M8 25L87 20M2 37L96 32M14 49L91 44M3 61L98 56M9 74L87 68M1 87L95 81" stroke-dasharray="13 1 27 2"/>',
      '<g fill="white"><circle cx="16" cy="21" r="3"/><circle cx="60" cy="12" r="1.5"/><circle cx="88" cy="43" r="2"/><circle cx="43" cy="69" r="4"/><circle cx="78" cy="88" r="2"/><circle cx="7" cy="83" r="1"/></g>',
      '<path d="M31 92L48 34L69 11L79 19L62 46L43 97ZM48 34L62 46M33 80L45 83M35 88L43 90"/>',
      '<path d="M20 45H58L68 90H12ZM26 45V33H51V45M61 66Q70 13 94 7Q95 46 61 66ZM61 66L83 23"/>',
      '<path d="M21 76C-7 6 103 -1 89 67C77 105 15 97 14 55M51 22L84 27L63 46"/>',
      '<path d="M3 76Q26 33 94 21M6 87Q40 44 88 35M5 95L95 47" stroke-width="5"/>',
      '<path d="M7 8Q35 16 91 8M8 33L86 26M5 55Q43 69 96 48M9 80L92 73" stroke-dasharray="19 2 8 1"/>'
    ],
    "Michael Jackson":[
      '<path d="M8 20H92V80H8Z"/><g fill="white">'+Array.from({length:12},(_,i)=>`<circle cx="${12+i*7}" cy="14" r="2"/><circle cx="${12+i*7}" cy="86" r="2"/>`).join('')+'</g>',
      '<circle cx="50" cy="50" r="43"/><circle cx="50" cy="50" r="31"/><circle cx="50" cy="50" r="12"/><path d="M82 10L73 53L65 62"/>',
      '<path d="M8 3Q41 24 20 97M24 3Q57 24 36 97M92 3Q59 24 80 97M76 3Q43 24 64 97"/>',
      '<path d="M50 4L61 35L95 37L68 59L77 94L50 74L23 94L32 59L5 37L39 35Z"/>',
      '<path d="M45 3L5 93H95L55 3Z"/><ellipse cx="50" cy="91" rx="44" ry="5"/>',
      '<path d="M5 61Q26 51 42 61L47 75H85Q97 76 95 86H42L15 81L6 85ZM19 56L25 44L42 49M53 13L58 23M69 8L73 20"/>',
      '<path d="M7 14H93V86H7ZM16 25H84V75H16M7 37H16M7 61H16M84 37H93M84 61H93"/><circle cx="39" cy="48" r="16"/><circle cx="72" cy="48" r="8"/>',
      '<path d="M8 81Q50 5 92 81M15 81H85M26 90H74"/><path d="M50 5V20M4 45L18 49M82 49L96 45"/>'
    ],
    "Sharks":[
      '<path d="M6 75Q31 48 47 8Q49 48 88 67M3 81Q26 72 48 82T97 80"/>',
      '<path d="M8 50Q40 16 79 50Q40 84 8 50ZM79 50L97 27V73Z"/><circle cx="26" cy="45" r="2"/>',
      '<path d="M4 35L15 70L27 35L39 70L51 35L63 70L75 35L87 70L97 35"/>',
      '<circle cx="28" cy="68" r="13"/><circle cx="60" cy="38" r="8"/><circle cx="44" cy="10" r="4"/><circle cx="81" cy="73" r="5"/>',
      '<path d="M5 25Q25 5 48 25T96 25M4 51Q31 28 50 51T97 51M5 78Q31 54 52 78T95 78"/>',
      '<path d="M5 15Q6 94 50 94Q95 94 95 15M12 35L22 44L25 29M75 29L78 44L88 35M22 66L35 70L35 56M65 56V70L78 65"/>',
      '<path d="M5 30Q26 9 49 30T95 30M12 45L84 41M7 66Q47 83 93 61M32 92L75 83"/>',
      '<path d="M6 69Q44 16 80 41L96 28L90 53L98 73L79 60Q39 92 6 69ZM38 48L46 32M20 64H44"/>'
    ]
  };
  loopBodies["Fullmetal Alchemist"].push('<path d="M8 70Q-3 5 61 8Q103 13 92 72M14 80L18 91M32 5L31 15M82 83L90 94M5 36L15 38" stroke-dasharray="14 3 2 3"/>');
  const loopFallback={
    "Ship":'<path d="M8 64H92L76 85H26ZM48 12V63M51 16L81 56H51ZM44 24L20 55H44"/>',
    "Fisheye Visual":'<ellipse cx="50" cy="50" rx="45" ry="28"/><ellipse cx="50" cy="50" rx="24" ry="42"/>',
    "Visual":'<path d="M8 28Q50 2 92 28M8 50Q50 25 92 50M8 73Q50 49 92 73"/>',
    "Constellation":'<path d="M11 70L34 26L65 59L88 14M34 26L60 10"/><circle cx="11" cy="70" r="4"/><circle cx="34" cy="26" r="4"/><circle cx="65" cy="59" r="4"/><circle cx="88" cy="14" r="4"/>',
    "Spotlight":'<path d="M45 5L6 87H94L55 5Z"/><ellipse cx="50" cy="87" rx="44" ry="5"/>',
    "Ribbon":'<path d="M8 88C99 90 4 12 92 12M8 75C99 77 4 0 92 0"/>',
    "Sunflower":'<circle cx="50" cy="50" r="15"/>'+Array.from({length:9},(_,i)=>`<ellipse cx="50" cy="20" rx="7" ry="17" transform="rotate(${i*40} 50 50)"/>`).join(''),
    "Spider-Verse":'<path d="M50 0V47M42 56L25 43L12 28M42 64L21 62L8 51M42 73L23 83L12 98M58 56L75 43L88 28M58 64L79 62L92 51M58 73L77 83L88 98"/><circle cx="50" cy="54" r="6"/><ellipse cx="50" cy="70" rx="10" ry="15"/>',
    "Punk Rocker":'<path d="M57 4L19 53L46 48L34 96L88 35L60 42Z"/>',
    "Haikyuu":'<circle cx="50" cy="50" r="39"/><path d="M26 19Q62 37 76 79M11 51Q52 31 72 18M26 82Q40 50 90 48"/>'
  };
  function actorImage(style,index){
    const key=style+"|"+index;
    if(actorImages.has(key))return actorImages.get(key);
    const body=loopBodies[style]?.[index]||loopFallback[style];
    const image=body?'url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'+body+'</svg>')+'")':"none";
    if(actorImages.size>=64)actorImages.clear();actorImages.set(key,image);actorBuilds++;return image;
  }
  function renderActors(active,progress,width,height,media){
    const art=stage?.querySelector?.(".loop-art")||(stage?.children&&Array.from(stage.children).find(n=>n.className==="loop-art"));if(!art)return;
    const pass=scenePass(),enhanced=sceneStyles.has(visualStyle),count=enhanced?Math.max(0,pass-(visualStyle==="Fullmetal Alchemist"?1:2)):["Simple","Blue Lock"].includes(visualStyle)?0:1;
    const key=visualStyle+"|"+pass;
    if(art.dataset.key!==key){art.dataset.key=key;Array.from(art.children).forEach((item,index)=>{item.hidden=index>=count;item.style.setProperty("--actor-image",index<count?actorImage(visualStyle,index):"none");});}
    const stamp=performance.now()/1000,playing=!media.paused&&!playback?.paused&&!playback?.buffering&&!reducedMotion.matches;
    if(actorIdentity!==publication.mediaId){actorIdentity=publication.mediaId;actorPhase=0;actorStamp=stamp;}
    if(playing)actorPhase+=Math.min(.05,Math.max(0,stamp-actorStamp));actorStamp=stamp;
    art.dataset.phase=String(actorPhase);art.dataset.builds=String(actorBuilds);art.dataset.cache=String(actorImages.size);art.dataset.running=String(playing&&count>0);
    const t=reducedMotion.matches?0:actorPhase,positions=[[.86,.17,.19],[.13,.77,.18],[.12,.17,.15],[.87,.78,.16],[.50,.89,.24],[.50,.12,.21],[.12,.49,.12],[.88,.48,.13],[.5,.92,.26]];
    Array.from(art.children).forEach((item,index)=>{if(index>=count)return;let[x,y,size]=positions[index],angle=Math.sin(t*.6+index)*9,dx=Math.sin(t*.7+index)*width*.012,dy=Math.cos(t*.6+index)*height*.012;
      if(visualStyle==="Spider-Verse"){angle=Math.sin(t*1.35)*18;dy=Math.sin(t*1.9)*height*.012;dx=0;size=.23;}
      else if(visualStyle==="Fullmetal Alchemist"&&index<3){angle=t*(index%2?-11:9);x=.5;y=.5;size=[.70,.82,.66][index];}
      else if(visualStyle==="Naruto"&&index===0){angle=t*88;}
      else if(visualStyle==="Michael Jackson"&&index===1){angle=t*32;}
      else if(visualStyle==="Sharks"&&[0,1,7].includes(index)){dx=Math.sin(t*.6+index)*width*.05;dy=Math.sin(t*.8+index)*height*.02;angle=Math.cos(t*.6+index)*8;}
      else if(visualStyle==="Haikyuu"){dx=Math.sin(t*.8)*width*.06;dy=-Math.abs(Math.sin(t*.8))*height*.05;angle=t*22;}
      const extent=Math.max(16,Math.min(width,height)*size);item.style.width=extent+"px";item.style.height=extent+"px";
      item.style.transform=`translate(${width*x+dx}px,${height*y+dy}px) translate(-50%,-50%) rotate(${angle}deg)`;
      item.style.opacity=String((visualStyle==="Fullmetal Alchemist"&&index<3?.26:index===0?.66:.36)+(pass>=10?.05:0));
    });
  }
  // Original lyric-associated pen drawings and comic actors. The two semantic
  // slots retain outgoing geometry through fast cues; no SVG/DOM is made per frame.
  const wordDoodles={
    heart:'<path d="M50 82C-10 47 17 4 49 31C80 1 112 46 50 82Z"/><path d="M12 14L20 24M84 9L79 22M5 53H18M82 67L94 73"/>',
    home:'<path d="M13 88V37H29V20H43V37H58V11H73V37H87V88ZM6 88H96M40 88V64Q50 51 60 64V88M19 51H27M66 51H74M49 41V47"/>',
    road:'<path d="M9 92Q83 69 44 43Q14 22 85 7M29 94Q103 68 65 42Q37 23 98 10"/><path d="M20 88L34 83M50 75L61 70M61 51L54 44M45 33L43 27M61 16L74 12"/>',
    sky:'<path d="M50 6L60 36L92 38L67 58L76 90L50 71L24 90L33 58L8 38L40 36Z"/><path d="M4 12L17 21M83 13L94 5M1 80L15 73M89 78L97 85"/>',
    fire:'<path d="M50 94C8 93 9 57 31 39Q34 58 44 59Q36 27 65 6Q58 30 79 52C99 78 77 96 50 94Z"/><path d="M43 88Q28 72 49 55Q47 69 60 76L57 90M12 31L17 40M82 17L76 27"/>',
    music:'<path d="M30 73V18L83 7V63M30 30L83 19"/><ellipse cx="20" cy="77" rx="15" ry="11" transform="rotate(-20 20 77)"/><ellipse cx="72" cy="67" rx="15" ry="11" transform="rotate(-20 72 67)"/><path d="M6 38L13 43M55 89L63 96"/>',
    time:'<circle cx="50" cy="50" r="39"/><path d="M50 21V51L69 65M50 13V18M50 82V87M13 50H18M82 50H87M12 10L3 28L23 24M87 88L96 70L77 75"/>',
    water:'<path d="M4 35Q17 15 31 35T59 35T87 35M6 59Q20 39 34 59T62 59T91 59M5 82Q19 64 33 82T61 82T91 82M29 3L23 15M63 4L57 17M88 7L83 20"/>',
    flight:'<path d="M7 57Q26 24 48 48Q71 14 94 36Q73 41 58 61L46 68L34 59L7 57Z"/><path d="M3 77L25 69M10 88L32 78M65 12L70 6M87 61L95 65"/>',
    flower:'<circle cx="50" cy="40" r="12"/><path d="M50 27C24 -2 12 26 36 37C-1 46 20 69 40 50C39 87 70 79 61 50C92 69 104 38 64 37C89 7 57 -3 50 27ZM50 54V96M49 80Q21 57 19 79Q28 94 49 86M51 70Q76 53 80 72Q67 83 51 78"/>',
    abstract:'<path d="M13 70C-9 7 93 1 88 56C83 101 18 101 23 48C27 19 72 30 63 58C58 75 38 63 45 52M15 82L8 91M83 15L96 9M81 87L94 93"/>'
  };
  const wordArtBodies={
    'Punk Rocker':[
      '<path d="M9 17H91L98 36L50 91L2 36ZM9 17L50 32L91 17M2 36H98M22 48L50 78L79 47"/><path d="M64 27Q30 16 29 37Q29 51 60 48Q80 49 70 63Q59 76 37 62"/>',
      '<path d="M36 10Q58 8 65 24Q60 43 93 85Q68 75 54 91Q36 78 6 88Q37 47 36 10Z"/><path d="M36 10Q28 47 6 88M47 29Q41 60 24 83M57 32Q58 62 70 80"/>',
      '<path d="M6 91Q37 27 94 10M8 73Q46 21 79 16M26 94Q49 46 91 28M69 9L94 10L86 35"/>',
      '<path d="M50 9V30M50 70V93M8 50H31M70 50H94M21 21L35 35M67 67L84 84M19 82L34 67M68 33L84 17"/><circle cx="50" cy="50" r="13"/>',
      '<path d="M5 67L16 39L34 49L49 8L62 40L91 27L79 58L96 85L64 79L50 97L38 76L11 89L23 65Z"/>',
      '<path d="M12 84Q28 20 75 12Q42 36 44 61Q57 88 87 69M13 91Q53 47 92 45M18 65L10 56M91 73L97 83"/>',
      '<path d="M4 87H96M8 87V49H22V87M28 87V33H42V87M48 87V13H62V87M68 87V38H82V87M88 87V61H96M54 13V4M6 98H93"/>',
      '<path d="M50 8L60 37L91 40L67 59L75 90L50 72L25 90L33 59L9 40L40 37Z"/><path d="M4 8L19 20M83 17L96 5M4 93L17 81M86 80L97 92"/>'
    ],
    Sunflower:[
      '<path d="M3 91H97M9 91V44H25V91M31 91V27H49V91M55 91V9H73V91M80 91V37H94V91M15 52V61M38 39V49M62 21V31M62 41V51M62 62V72M85 48V59M37 63V73M54 9L64 2L73 9"/>',
      '<path d="M29 13Q50 -6 71 13L82 39L96 49L83 75L72 68V94H28V68L17 76L4 49L18 39Z"/><path d="M29 13Q28 46 50 47Q72 46 71 13M21 44L28 68M79 44L72 68M50 48V87M35 70H65V86H35M34 26L45 30L41 36L34 31M66 26L55 30L59 36L66 31M43 62L36 57M43 67L35 71M57 62L64 57M57 67L65 71M50 58V75"/><ellipse cx="50" cy="66" rx="5" ry="7"/>',
      '<path d="M50 0L48 52M50 0L6 77M50 0L93 78M50 0L14 25M50 0L87 27M36 10Q50 19 64 10M25 25Q50 39 76 25M17 42Q50 61 85 42M8 61Q49 84 94 61"/>',
      '<path d="M8 63Q28 47 46 61L53 77L80 78Q95 78 96 89H47L20 81L8 85ZM25 55L30 42L45 49M35 62L43 65M39 69L47 71M15 89H94M7 95H95"/>',
      '<path d="M17 6H83V82H17ZM24 15H76V45H24ZM17 54H83M32 54V73M68 54V73M26 66H38M62 66H74M25 82L10 98M75 82L90 98M18 90H82M31 6V0M69 6V0"/>',
      wordDoodles.flower,
      '<path d="M8 86Q51 -1 94 15M13 95Q57 17 96 29M5 73Q25 29 48 22M58 13L75 11M90 6L98 6"/><path d="M48 40L33 33L21 18M46 49L25 49L12 40M54 41L69 31L80 15M55 50L77 48L92 35"/><ellipse cx="50" cy="53" rx="7" ry="12"/>',
      '<circle cx="24" cy="23" r="3"/><circle cx="40" cy="23" r="3"/><circle cx="56" cy="23" r="3"/><circle cx="72" cy="23" r="3"/><circle cx="24" cy="41" r="3"/><circle cx="40" cy="41" r="3"/><circle cx="56" cy="41" r="3"/><path d="M9 73L43 56L39 73L90 64M44 83L86 79M11 92L32 86"/>'
    ]
  };
  function wordArtImage(key,body){
    if(wordArtImages.has(key))return wordArtImages.get(key);
    const value='url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">'+body+'</svg>')+'")';
    if(wordArtImages.size>=128)wordArtImages.clear();wordArtImages.set(key,value);wordArtBuilds++;return value;
  }
  function renderWordArt(active,width,height,media){
    const art=stage?.querySelector?.('.word-art')||(stage?.children&&Array.from(stage.children).find(n=>n.className==='word-art'));if(!art)return;
    const pass=wordArtPass(),supported=wordArtStyles.has(visualStyle);art.hidden=!supported||pass<2;if(art.hidden)return;
    const key=visualStyle+'|'+pass,children=Array.from(art.children),t=reducedMotion.matches?0:actorPhase;
    if(art.dataset.key!==key){art.dataset.key=key;art.dataset.semantic='';art.dataset.slot='0';
      children.forEach((item,i)=>{item.hidden=true;item.style.opacity='0';item.style.maskImage='none';if(i>=2&&visualStyle!=='Divide Ink'&&i-2<Math.min(8,pass-1)){item.hidden=false;item.style.maskImage=wordArtImage(visualStyle+'|'+(i-2),wordArtBodies[visualStyle][i-2]);}});
    }
    if(visualStyle==='Divide Ink'&&pass>=3){
      const category=flatWords[active].doodleCategory||'abstract';
      if(art.dataset.semantic!==category){
        const slot=1-Number(art.dataset.slot||0),old=children[1-slot],next=children[slot];
        old.dataset.retiredAlpha=String(Math.min(1,Math.max(0,Number(old.style.opacity||0)/.82)));old.dataset.retiredAt=String(t);old.dataset.retiring='true';next.dataset.beganAt=String(t);next.dataset.retiring='false';
        if(media.paused||playback?.paused){old.dataset.retiredAt=String(t-.26);next.dataset.beganAt=String(t-.22);}
        next.hidden=false;next.style.maskImage=wordArtImage('divide|'+category,wordDoodles[category]);next.dataset.category=category;
        art.dataset.slot=String(slot);art.dataset.semantic=category;
      }
      for(let i=0;i<2;i++){const item=children[i];if(item.hidden)continue;
        const retiring=item.dataset.retiring==='true',age=Math.max(0,t-Number(item.dataset[retiring?'retiredAt':'beganAt']||0));
        const fade=reducedMotion.matches?1:Math.min(1,age/(retiring?.26:.22));
        if(retiring&&(pass<8||fade>=1)){item.hidden=true;continue;}
        const extent=Math.min(width*.28,height*.29),x=width*.81,y=height*(.20+Math.sin(t*.55)*.012);
        item.style.width=extent+'px';item.style.height=extent+'px';item.style.transform=`translate(${x}px,${y}px) translate(-50%,-50%) rotate(${Math.sin(t*.65+i)*4}deg)`;
        item.style.filter=pass>=4?'drop-shadow(.65px .5px 0 var(--primary))':'none';item.style.opacity=String((retiring?(1-fade)*Number(item.dataset.retiredAlpha||0):fade)*.82);item.style.clipPath=pass>=4?`inset(0 ${retiring?0:(1-fade)*100}% 0 0)`:'none';
      }
      if(pass>=6){const item=children[2];item.hidden=false;item.style.maskImage=wordArtImage('divide|'+(flatWords[Math.max(0,active-1)].doodleCategory||'abstract'),wordDoodles[flatWords[Math.max(0,active-1)].doodleCategory||'abstract']);item.style.width=Math.min(width,height)*.17+'px';item.style.height=item.style.width;item.style.transform=`translate(${width*.16}px,${height*.79}px) translate(-50%,-50%) rotate(${Math.sin(t*.45)*7}deg)`;item.style.opacity='.38';}
      if(pass>=7){const item=children[3];item.hidden=false;item.style.maskImage=wordArtImage('divide|brush',loopBodies['Divide Ink'][3]);const extent=Math.min(width,height)*.19;item.style.width=extent+'px';item.style.height=extent+'px';item.style.transform=`translate(${width*.86}px,${height*.77}px) translate(-50%,-50%) rotate(${Math.sin(t*.9)*11-13}deg)`;item.style.opacity='.55';}
      if(pass>=8){const item=children[4];item.hidden=false;item.style.maskImage=wordArtImage('divide|scatter',loopBodies['Divide Ink'][2]);const extent=Math.min(width,height)*.27;item.style.width=extent+'px';item.style.height=extent+'px';item.style.transform=`translate(${width*.49}px,${height*.86}px) translate(-50%,-50%) rotate(${Math.sin(t*.4)*5}deg)`;item.style.opacity='.33';}

    }else if(visualStyle!=='Divide Ink'){
      const positions=[[.86,.18,.25],[.15,.76,.24],[.14,.17,.25],[.86,.79,.22],[.5,.88,.29],[.5,.12,.22],[.88,.49,.18],[.12,.49,.18]];
      children.slice(2).forEach((item,i)=>{if(item.hidden)return;let[x,y,size]=positions[i],dx=0,dy=0,angle=Math.sin(t*.55+i)*6;
        if(pass>=7){dx=Math.sin(t*.7+i)*width*.012;dy=Math.cos(t*.8+i)*height*.012;}
        if(visualStyle==='Punk Rocker'&&i===1){angle=Math.sin(t*1.25)*15;dy=Math.sin(t*1.1)*height*.02;}
        if(visualStyle==='Punk Rocker'&&i===2){dx=Math.sin(t*.45)*width*.035;angle=Math.sin(t*.45)*8;}
        if(visualStyle==='Sunflower'&&i===0&&pass>=8){dx=Math.sin(t*.25)*width*.025;angle=-4;}
        if(visualStyle==='Sunflower'&&i===6){dx=Math.sin(t*1.1)*width*.03;dy=Math.sin(t*1.3)*height*.018;angle=Math.sin(t*1.1)*12;}
        const extent=Math.max(18,Math.min(width,height)*size);item.style.width=extent+'px';item.style.height=extent+'px';item.style.transform=`translate(${width*x+dx}px,${height*y+dy}px) translate(-50%,-50%) rotate(${angle}deg)`;
        item.style.opacity=String(i===0?.76:i===1?.58:.35+(pass>=10?.07:0));
      });
    }
    art.dataset.builds=String(wordArtBuilds);art.dataset.cache=String(wordArtImages.size);art.dataset.phase=String(t);
  }
  function setText(node, value) { if (node.textContent !== value) node.textContent = value; }

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function ensureHidingRule() {
    if (document.getElementById("mac-beats-native-lyrics-rule")) return;
    const style = element("style");
    style.id = "mac-beats-native-lyrics-rule";
    style.textContent = `ytmusic-tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"][data-mac-beats-mode="macBeats"] > :not(#${rootID}), #tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"][data-mac-beats-mode="macBeats"] > :not(#${rootID}) {display:none!important}`;
    (document.head || document.documentElement).append(style);
  }

  function unmount() {
    finishRestHandoff(); lastPresentationKind="";lastPresentationSample=null; handoffIdentity="";
    resizeObserver?.disconnect(); resizeObserver = null;
    cancelAnimationFrame(layoutFrame); layoutFrame = 0; panelWidth = panelHeight = 0;
    if (container) container.removeAttribute("data-mac-beats-mode");
    host?.remove();
    container = host = shadow = scroller = badge = message = stage = styleSelect = sourceLabel = footNote = textModeButton = readingLabel = null;
    stageNodes.clear(); stageEdges = []; flatWords = []; lineIndexes = []; lineLayoutCache = null; stageKey = stagePresentationKey = "";
    lineNodes = []; wordNodes = []; buttons = [];
    renderKey = ""; activeLine = activeWord = -1;
    cancelAnimationFrame(frame); frame = 0;
  }

  function measurePanel() {
    if (!container || !host) return;
    const rect = container.getBoundingClientRect?.();
    const width = Math.max(0, rect?.width ?? container.clientWidth ?? 0);
    // The native lyrics renderer can be taller than the side panel. Intersect
    // its top with actual clipping/scroll ancestors, not a fixed vh stage.
    let bottom = Infinity;
    for (let node = container.parentElement; node; node = node.parentElement) {
      const bounds = node.getBoundingClientRect?.();
      if (!bounds || bounds.height <= 0) continue;
      const overflow = typeof getComputedStyle === "function" ? getComputedStyle(node).overflowY : "";
      if (/auto|scroll|hidden|clip/.test(overflow)) bottom = Math.min(bottom, bounds.bottom);
    }
    const documentHeight = document.documentElement?.clientHeight;
    if (documentHeight > 0) bottom = Math.min(bottom, documentHeight);
    const height = Math.max(0, Number.isFinite(bottom) && rect ? bottom - Math.max(0, rect.top)
      : rect?.height ?? container.clientHeight ?? 0);
    if (Math.abs(width - panelWidth) < .5 && Math.abs(height - panelHeight) < .5) return;
    finishRestHandoff(); lastPresentationKind="";lastPresentationSample=null;
    panelWidth = width; panelHeight = height; lineLayoutCache = null;
    if (height > 0) host.style.setProperty("--panel-height", `${height}px`);
    host.toggleAttribute("data-short", height > 0 && height < 340);
    host.toggleAttribute("data-tiny", height > 0 && height < 220);
  }
  function scheduleLayout() {
    if (layoutFrame || !host) return;
    layoutFrame = requestAnimationFrame(() => { layoutFrame = 0; measurePanel(); updateState(); });
  }

  function mount(target) {
    if (target === container && host?.isConnected) return;
    unmount();
    ensureHidingRule();
    container = target;
    host = element("div"); host.id = rootID;
    shadow = host.attachShadow({mode: "open"});
    const style = element("style");
    style.textContent = `
      :host {display:block;min-width:0;max-width:100%;container-type:inline-size;color:#f7f5f8;font:14px/1.5 system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;--accent:#ff80ab;--muted:#a5a0ac;color-scheme:dark}
      :host([data-ready]){display:flex;flex-direction:column;height:var(--panel-height,100%);max-height:var(--panel-height,100%);overflow:hidden}
      * {box-sizing:border-box} .header{position:sticky;top:0;z-index:2;display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:10px;padding:18px 20px 16px;background:transparent;border-bottom:1px solid #ffffff13}
      .brand{display:flex;gap:9px;align-items:center;font-size:15px;letter-spacing:-.3px;font-weight:750}.mark{display:flex;gap:3px;align-items:center;height:18px}.mark i{display:block;width:3px;border-radius:3px;background:var(--accent);height:11px}.mark i:nth-child(2){height:18px}.mark i:nth-child(3){height:14px}.mark i:nth-child(4){height:8px}
      .switch{display:flex;background:#ffffff0b;border:1px solid #ffffff12;border-radius:10px;padding:3px;gap:2px}button{font:inherit;cursor:pointer;color:#bdb7c4;background:transparent;border:0;border-radius:7px;padding:6px 11px;font-size:12px;font-weight:650;white-space:nowrap}button[aria-checked=true]{color:#fff;background:#ffffff18;box-shadow:0 1px 4px #0005}button:focus-visible{outline:2px solid var(--accent);outline-offset:2px}button:hover{color:#fff}
      .reading-toggle{border:1px solid #ffffff24;border-radius:10px;padding:7px 10px;color:#e2dce8;transition:color .2s,border-color .2s,background-color .2s}.reading-toggle[aria-pressed=true]{border-color:color-mix(in srgb,var(--accent) 60%,transparent);background:color-mix(in srgb,var(--accent) 12%,transparent);color:#fff}.reading-origin{color:var(--accent);font-weight:600}.reading-origin[hidden]{display:none}
      .header{flex:none;min-width:0}.body{padding:0 clamp(8px,4cqw,20px) 12px;min-width:0;min-height:0}:host([data-ready]) .body{display:grid;grid-template-rows:auto auto minmax(0,1fr) auto;flex:1;overflow:hidden}.meta{grid-row:1;display:flex;gap:8px;align-items:center;flex-wrap:wrap;padding:15px 0 9px;font-size:11px;font-weight:600;color:var(--muted)}.badge{border:1px solid #ffffff16;border-radius:20px;padding:3px 8px}.state{grid-row:2;color:var(--muted);font-size:13px;padding:20px 0;max-width:38em}.state:empty{display:none}
      .lines{grid-row:3;grid-column:1;height:100%;min-height:0;overflow-y:auto;overscroll-behavior:contain;padding:24px 4px 35% 0;scrollbar-width:thin;scrollbar-color:#ffffff20 transparent;mask-image:linear-gradient(transparent,#000 5%,#000 92%,transparent)}
      .line{font-size:clamp(18px,5.3cqw,34px);line-height:1.35;font-weight:750;letter-spacing:-.7px;color:#69646e;margin:0 0 .7em;transition:color .2s,opacity .2s;overflow-wrap:anywhere}.line.active{color:#f9f7fa}.line.past{color:#948d9c}.word{background-image:linear-gradient(90deg,var(--accent) 0 var(--progress,0%),currentColor var(--progress,0%) 100%);background-clip:text;-webkit-background-clip:text;-webkit-text-fill-color:transparent}.word.done{color:var(--accent)}
      .foot{grid-row:4;font-size:11px;color:#827b8b;padding-top:8px}.body[hidden],.lines[hidden]{display:none}:host([data-default]) .header{margin-bottom:12px}:host([data-default]) .body{display:none}

      select{font:inherit;font-size:12px;font-weight:650;color:#f6f2fa;border:1px solid #ffffff24;border-radius:9px;background:#25222b;padding:7px 27px 7px 10px;max-width:170px;cursor:pointer}select:focus-visible{outline:2px solid var(--accent);outline-offset:2px}select:disabled{opacity:.4;cursor:default}.style-picker{display:flex;gap:8px;align-items:center;font-size:11px;color:var(--muted)}
      /* The Lyrics tab owns the canvas. Styles paint glyphs and bounded marks only. */
      :host,.header,.body,.stage,.lines{background:transparent}
      .stage{grid-row:3;grid-column:1;position:relative;height:100%;min-height:0;min-width:0;overflow:hidden;isolation:isolate;background:transparent;contain:layout paint;container-type:size}
      .stage[hidden]{display:none}.scene-word{position:absolute;left:50%;top:50%;white-space:normal;overflow-wrap:anywhere;max-width:94%;text-align:center;font-size:clamp(14px,7cqw,56px);font-weight:800;letter-spacing:-.045em;line-height:1.12;transform-origin:50% 50%;will-change:transform,opacity;transition:transform .58s cubic-bezier(.2,.78,.2,1),opacity .5s,color .22s,filter .4s;color:var(--primary,#ddd2f4);z-index:2}
      .handoff-retiring{position:absolute;inset:0;z-index:3;pointer-events:none!important;transform-origin:50% 50%;will-change:transform,opacity;contain:layout style;overflow:visible}
      .handoff-retiring *,.handoff-incoming,.handoff-immediate{transition:none!important;animation:none!important;pointer-events:none!important}
      .handoff-motif{position:absolute;left:50%;top:50%;width:min(34%,160px);height:min(54%,140px);z-index:1;background:var(--accent);mask-size:contain;mask-position:center;mask-repeat:no-repeat;-webkit-mask-size:contain;-webkit-mask-position:center;-webkit-mask-repeat:no-repeat;pointer-events:none;transform-origin:50% 50%;will-change:transform,opacity}
      .scene-word span{display:inline-block;white-space:pre}.scene-word.current{color:#fff;z-index:4;transition:transform .28s cubic-bezier(.2,.78,.2,1),opacity .06s,color .10s,filter .12s}.scene-word.retired{opacity:0!important;pointer-events:none}.scene-word.current::after{content:"";position:absolute;inset:-3px -5px;background:var(--accent);z-index:-1;border-radius:1px;opacity:0}.edge{position:absolute;height:1px;background:linear-gradient(90deg,transparent,var(--accent),transparent);transform-origin:0 50%;opacity:.38;z-index:0;pointer-events:none;transition:width .55s,transform .55s,opacity .4s}
      :host([data-style="Ship"]) .scene-word.current,:host([data-style="Fisheye"]) .scene-word.current,:host([data-style="Fisheye Visual"]) .scene-word.current,:host([data-style="Visual"]) .scene-word.current{color:var(--ink,#111)}
      :host([data-style="Ship"]) .current::after,:host([data-style="Fisheye"]) .current::after,:host([data-style="Fisheye Visual"]) .current::after,:host([data-style="Visual"]) .current::after{opacity:1}
      :host([data-style="Fisheye"]) .scene-word,:host([data-style="Fisheye Visual"]) .scene-word{font-style:italic}
      :host([data-style="Visual"]) .current::before,:host([data-style="Fisheye Visual"]) .current::before{content:"✦";position:absolute;right:-.75em;top:15%;font-size:.6em;color:var(--accent)}
      :host([data-style="Constellation"]) .scene-word{font-weight:550;letter-spacing:-.025em}:host([data-style="Constellation"]) .scene-word::before{content:"✦";display:block;color:var(--accent);font-size:.5em;text-shadow:0 0 14px var(--accent)}:host([data-style="Constellation"]) .current{text-shadow:0 0 24px color-mix(in srgb,var(--accent) 30%,transparent)}
      :host([data-style="Orbit"]) .stage::before{content:"";position:absolute;left:10%;top:25%;width:80%;height:50%;border:1px solid color-mix(in srgb,var(--accent) 25%,transparent);border-radius:50%;transform:rotate(-12deg)}
      :host([data-style="Ripple"]) .stage::before,:host([data-style="Ripple"]) .stage::after{content:"";position:absolute;left:50%;top:50%;width:65%;aspect-ratio:1;border:1px solid color-mix(in srgb,var(--accent) 36%,transparent);border-radius:50%;transform:translate(-50%,-50%);animation:ripple 4s linear infinite;pointer-events:none}:host([data-style="Ripple"]) .stage::after{animation-delay:-2s}
      :host([data-style="Spotlight"]) .current::after{opacity:.8;inset:auto 0 -18px;height:2px;transform:scaleX(var(--word-progress,0));transform-origin:0 50%;background:linear-gradient(90deg,var(--accent),#fff)}
      :host([data-style="Ribbon"]) .stage::before,:host([data-style="Waveform"]) .stage::before{content:"";position:absolute;left:0;right:0;top:60%;height:1px;background:linear-gradient(90deg,transparent,var(--accent),transparent);opacity:.4;transform:rotate(-4deg)}
      
      :host([data-style="Divide Ink"]) .scene-word{font-family:"Noteworthy","Marker Felt",cursive;font-weight:400;text-transform:uppercase;letter-spacing:.11em;color:#fff}
      :host([data-style="Divide Ink"]) .current-line::before,:host([data-style="Divide Ink"]) .current-line::after{content:"";position:absolute;inset:-.22em -.38em;z-index:-1;border-radius:0;background:#06090d;mask-image:url("${brushMask}");mask-size:100% 100%;mask-repeat:no-repeat;opacity:.82}
      :host([data-style="Divide Ink"]) .current-line::before{background:repeating-linear-gradient(0deg,#06090d 0 3px,#1d303bcc 3px 3.5px,#06090d 3.5px 6px)}
      :host([data-style="Divide Ink"]) .current-line.current::after{opacity:1;transform:scaleX(var(--word-progress,0));transform-origin:0 50%;border:0}
      :host([data-style="Sunflower"]) .stage{perspective:850px}
      :host([data-style="Sunflower"]) .scene-word{font-family:"Avenir Next Condensed","Noteworthy","Arial Narrow",sans-serif;font-weight:600;text-transform:uppercase;letter-spacing:.035em;color:#f8f0d9;text-shadow:.8px .5px 0 #e24a8db3,-.8px -.3px 0 #36c5dc9c}
      :host([data-style="Sunflower"]) .current-line{font-style:normal;color:#fff7df}
      :host([data-style="Sunflower"]) .current{color:color-mix(in srgb,var(--accent) 12%,#f7d57b);text-shadow:1px .7px 0 #dc577eaa,-1px -.4px 0 #31b5ceaa}
      :host([data-style="Sunflower"]) .current::after{opacity:.65;inset:auto -.08em -.15em;height:.055em;background:#e7b745;transform:scaleX(var(--word-progress,0));transform-origin:0 50%}
      
      :host([data-style="Spider-Verse"]) .scene-word{font-family:Impact,"Arial Black",sans-serif;font-weight:900;font-style:italic;letter-spacing:.005em;text-transform:uppercase;color:#f9f4e8;text-shadow:1.5px 1px 0 #27c5e2,-1.5px -1px 0 #ee416b;-webkit-text-stroke:.45px #17131b}
      :host([data-style="Spider-Verse"]) .current-line::before{content:"";position:absolute;inset:-.15em -.2em;z-index:-1;background:#131420bd;clip-path:polygon(0 7%,94% 0,100% 81%,7% 100%)}
      :host([data-style="Spider-Verse"]) .current{color:#fff;text-shadow:2px 1px 0 #1cc9e5,-2px -1px 0 #fc3a64}
      
      :host([data-style="Sharks"]) .scene-word{font-family:"Avenir Next Condensed","Arial Narrow",sans-serif;font-weight:300;text-transform:uppercase;letter-spacing:.065em;color:#eae5bb}
      :host([data-style="Sharks"]) .current{color:#fff4cc;text-shadow:0 1px 0 #092f3d}
      
      :host([data-style="After Hours"]) .scene-word{font-family:"Noteworthy","Marker Felt",cursive;font-weight:400;text-transform:uppercase;letter-spacing:.02em;color:#e7f5fa}
      :host([data-style="After Hours"]) .current{color:#fff;text-shadow:0 0 8px #b5efff44}
      .scene-art{display:none;position:absolute;inset:0;pointer-events:none;z-index:0;opacity:.35}.scene-art i{display:none}
      :host([data-style="Sunflower"]) .scene-art,:host([data-style="Spider-Verse"]) .scene-art,:host([data-style="Sharks"]) .scene-art,:host([data-style="After Hours"]) .scene-art{display:block}
      :host([data-style="Sunflower"]) .scene-art{background:linear-gradient(90deg,transparent 84%,#6199bb66 85% 88%,transparent 89%),linear-gradient(0deg,transparent 84%,#dfbc6566 85% 88%,transparent 89%),radial-gradient(circle,#d6c0dc44 .8px,transparent 1px);background-size:39px 52px,39px 52px,6px 6px;transform:perspective(500px) rotateY(-13deg) rotate(-5deg) scale(1.12);mask-image:linear-gradient(125deg,transparent 3%,#0009,transparent 95%)}
      :host([data-style="Sunflower"]) .scene-art::before,:host([data-style="Sunflower"]) .scene-art::after{content:"";position:absolute;width:24%;height:3px;left:6%;top:17%;background:var(--accent);transform:rotate(-15deg);box-shadow:8px 9px 0 #a6dae677,-4px 15px 0 #ebca5766}
      :host([data-style="Sunflower"]) .scene-art::after{left:auto;right:4%;top:78%;transform:rotate(-28deg)}
      :host([data-style="Spider-Verse"]) .scene-art::before,:host([data-style="Spider-Verse"]) .scene-art::after{content:"";position:absolute;inset:0;background:repeating-radial-gradient(circle at 0 0,transparent 0 17px,#b3dff077 18px 19px,transparent 20px 34px),linear-gradient(30deg,transparent 49.8%,#cceaff77 50%,transparent 50.2%);mask-image:linear-gradient(135deg,#000,transparent 42%)}
      :host([data-style="Spider-Verse"]) .scene-art::after{transform:rotate(180deg)}
      :host([data-style="Sharks"]) .scene-art::before{content:"";position:absolute;left:50%;top:50%;width:min(72cqw,78cqh);aspect-ratio:1;border-radius:50%;background:repeating-conic-gradient(from 12deg,#0b263fee 0 22deg,transparent 23deg 30deg);mask-image:radial-gradient(circle,transparent 63%,#000 64% 68%,transparent 69%);transform:translate(-50%,-50%)}
      :host([data-style="Sharks"]) .scene-art i{display:block;position:absolute;left:50%;top:50%;width:clamp(8px,2cqw,17px);height:clamp(12px,4cqh,28px);background:#0d2d42;clip-path:polygon(50% 0,100% 100%,51% 72%,0 100%);transform:translate(-50%,-50%) rotate(calc(var(--i)*30deg)) translateY(calc(-1 * min(31cqw,34cqh)))}
      :host([data-style="After Hours"]) .scene-art i{display:block;position:absolute;left:calc(8% + var(--column)*28%);top:calc(13% + var(--row)*32%);width:clamp(18px,6cqw,46px);height:2px;background:#a4d1e175;transform:rotate(calc(-31deg + var(--i)*3deg))}
      :host([data-style="After Hours"]) .scene-art i::after{content:"";position:absolute;left:44%;top:-10px;width:2px;height:23px;background:#081d31;transform:rotate(-13deg)}
      .scene-word{font-family:system-ui,"Hiragino Kaku Gothic ProN","Yu Gothic","Noto Sans CJK JP",sans-serif}
      
      :host([data-style="Punk Rocker"]) .scene-word{font-family:Impact,"Arial Black",serif;text-transform:uppercase;letter-spacing:.01em;color:#f1e9cf}
      :host([data-style="Punk Rocker"]) .current-line span{background:#e8d6a9;color:#151216;padding:.02em .06em;margin:0 .015em;clip-path:polygon(0 5%,95% 0,100% 93%,6% 100%);transform:rotate(-3deg);box-shadow:1px 2px 0 #000}
      :host([data-style="Punk Rocker"]) .current-line span:nth-child(3n){font-family:Georgia,serif;background:#e43c49;color:#fff2d5;transform:rotate(4deg)}:host([data-style="Punk Rocker"]) .current-line span:nth-child(2n){font-family:Impact,sans-serif;background:#edc449;transform:rotate(2deg)}:host([data-style="Punk Rocker"]) .current-line span:nth-child(5n){background:#42afbb}
      :host([data-style="Punk Rocker"][data-iteration="5"]) .scene-word span:nth-child(3n+2){text-transform:lowercase}
      
      :host([data-style="Michael Jackson"]) .scene-word{font-family:Georgia,"Times New Roman",serif;font-style:italic;font-weight:450;letter-spacing:-.025em;color:#eee6d2}:host([data-style="Michael Jackson"]) .current{color:#fff6dc;text-shadow:0 0 13px #f3dfb52e}
      :host([data-style="Blue Lock"]) .scene-word{font-family:Impact,"Arial Narrow",sans-serif;font-weight:850;font-style:italic;text-transform:uppercase;letter-spacing:.025em;color:#cbefff}:host([data-style="Blue Lock"]) .current{color:#fff;text-shadow:2px 1px 0 #116dcc,-1px -1px 0 #24cbff}
      :host([data-style="Fullmetal Alchemist"]) .scene-word{font-family:Georgia,"Times New Roman",serif;text-transform:uppercase;font-weight:550;letter-spacing:.06em;color:#e3d2ac}:host([data-style="Fullmetal Alchemist"]) .current{color:#fff0d0;text-shadow:0 0 7px #eb7b2d44}
      :host([data-style="Naruto"]) .scene-word{font-family:"Marker Felt","Noteworthy",cursive;text-transform:uppercase;font-weight:650;letter-spacing:.035em;color:#f4d8b2}:host([data-style="Naruto"]) .current{color:#ffcd79;text-shadow:1px 2px 0 #4d1f18}
      :host([data-style="Haikyuu"]) .scene-word{font-family:Impact,"Arial Narrow",sans-serif;font-weight:800;font-style:italic;text-transform:uppercase;letter-spacing:.02em;color:#f0e7d6}:host([data-style="Haikyuu"]) .current{color:#ffb65e;text-shadow:1px 1px 0 #322426}
      :host([data-style="Punk Rocker"]) .scene-art,:host([data-style="Michael Jackson"]) .scene-art,:host([data-style="Blue Lock"]) .scene-art,:host([data-style="Fullmetal Alchemist"]) .scene-art,:host([data-style="Naruto"]) .scene-art,:host([data-style="Haikyuu"]) .scene-art{display:block;opacity:.33}
      :host([data-style="Punk Rocker"]) .scene-art::before{content:"";position:absolute;left:12%;top:13%;width:20%;height:18%;border:2px solid #ecddb9;clip-path:polygon(0 0,100% 6%,85% 71%,46% 100%,9% 77%);transform:rotate(-8deg)}:host([data-style="Punk Rocker"]) .scene-art::after{content:"";position:absolute;right:9%;bottom:12%;width:17%;height:28%;background:#edd29a;clip-path:polygon(46% 0,15% 53%,46% 50%,36% 100%,88% 40%,57% 45%)}
      :host([data-style="Michael Jackson"]) .scene-art::before{content:"";position:absolute;left:23%;right:23%;top:15%;height:29%;border-top:1px solid #e6d5a977;border-radius:50%;box-shadow:0 -12px 20px #e6cf8320;transform:rotate(-12deg)}:host([data-style="Michael Jackson"]) .scene-art::after{content:"";position:absolute;left:12%;right:12%;bottom:17%;height:13%;border-bottom:1px solid #e0c79577;background:repeating-linear-gradient(90deg,transparent 0 32px,#d8cda456 33px 35px,transparent 36px 54px);transform:perspective(300px) rotateX(45deg)}
      :host([data-style="Blue Lock"]) .scene-art::before{content:"";position:absolute;inset:12%;border:1px solid #29b8eb;clip-path:polygon(0 0,75% 0,100% 27%,100% 100%,19% 100%,0 74%);background:repeating-linear-gradient(118deg,transparent 0 42px,#29b8eb24 43px 44px,transparent 45px 72px)}:host([data-style="Blue Lock"]) .scene-art::after{content:"";position:absolute;left:42%;top:12%;width:16%;aspect-ratio:1;border:2px solid #5ac9ff;clip-path:polygon(25% 0,75% 0,100% 50%,75% 100%,25% 100%,0 50%)}
      :host([data-style="Fullmetal Alchemist"]) .scene-art::before{content:"";position:absolute;left:50%;top:50%;width:min(72cqw,78cqh);aspect-ratio:1;border:1px solid #d9b584;border-radius:50%;box-shadow:inset 0 0 0 10px #0000,inset 0 0 0 11px #d9b58466;transform:translate(-50%,-50%)}:host([data-style="Fullmetal Alchemist"]) .scene-art::after{content:"";position:absolute;left:50%;top:50%;width:min(56cqw,60cqh);aspect-ratio:1;background:repeating-conic-gradient(from 30deg,#d9b584aa 0 2deg,transparent 3deg 58deg,#d9b58488 59deg 61deg,transparent 62deg 120deg);clip-path:polygon(50% 0,100% 87%,0 87%);transform:translate(-50%,-50%)}
      :host([data-style="Naruto"]) .scene-art::before{content:"";position:absolute;left:50%;top:50%;width:min(66cqw,70cqh);aspect-ratio:1;border:2px solid #ed985c;border-left-color:transparent;border-radius:50%;box-shadow:inset 0 0 0 11px #0000,inset 0 0 0 12px #ed985c77;transform:translate(-50%,-50%) rotate(22deg)}:host([data-style="Naruto"]) .scene-art::after{content:"";position:absolute;left:8%;top:20%;width:12%;height:28%;background:#e1c4a1;clip-path:polygon(14% 0,100% 5%,88% 100%,0 91%);transform:rotate(-14deg);box-shadow:4px 4px 0 #693323}
      :host([data-style="Haikyuu"]) .scene-art::before{content:"";position:absolute;left:50%;top:50%;width:min(65cqw,72cqh);aspect-ratio:1;border:2px solid #e6b881;border-radius:50%;background:repeating-conic-gradient(from 23deg,transparent 0 57deg,#e6b881aa 58deg 60deg,transparent 61deg 120deg);transform:translate(-50%,-50%)}:host([data-style="Haikyuu"]) .scene-art::after{content:"";position:absolute;inset:13% 8%;background:repeating-linear-gradient(90deg,transparent 0 27px,#e2ceac44 28px 29px),repeating-linear-gradient(0deg,transparent 0 27px,#e2ceac44 28px 29px);mask-image:linear-gradient(transparent 55%,#0008)}
      :host([data-style="Punk Rocker"]) .scene-art i,:host([data-style="Blue Lock"]) .scene-art i,:host([data-style="Fullmetal Alchemist"]) .scene-art i,:host([data-style="Naruto"]) .scene-art i,:host([data-style="Haikyuu"]) .scene-art i i{display:block;position:absolute;left:calc(8% + var(--column)*28%);top:calc(12% + var(--row)*33%);width:clamp(5px,2cqw,13px);height:clamp(13px,5cqh,28px);background:var(--accent);opacity:.5;transform:rotate(calc(var(--i)*31deg));clip-path:polygon(35% 0,100% 16%,69% 100%,0 71%)}
      :host([data-style="Michael Jackson"]) .scene-art i{display:block;position:absolute;left:calc(12% + var(--column)*24%);top:calc(10% + var(--row)*34%);width:7px;height:7px;background:#e7c88b;clip-path:polygon(50% 0,62% 38%,100% 50%,62% 62%,50% 100%,38% 62%,0 50%,38% 38%)}:host([data-style="Michael Jackson"]) .scene-art i:first-child{left:70%;top:20%;width:38px;height:15px;background:linear-gradient(transparent 11px,#e8d2a5 12px 14px,transparent 15px);clip-path:none;transform:rotate(-9deg)}:host([data-style="Michael Jackson"]) .scene-art i:first-child::before{content:"";position:absolute;left:9px;top:0;width:21px;height:11px;border:1px solid #e8d2a5;border-radius:5px 5px 0 0;transform:skewX(-12deg)}
      :host([data-style="Fullmetal Alchemist"]) .scene-art i{background:none;border:1px solid #d9b584;border-radius:50%;clip-path:none;width:8px;height:17px}:host([data-style="Fullmetal Alchemist"]) .stage::before{content:"";position:absolute;left:12%;right:12%;bottom:20%;height:1px;background:linear-gradient(90deg,transparent,#d9b58477,transparent)}
      :host([data-style="Naruto"]) .scene-art i{clip-path:polygon(50% 0,61% 37%,100% 50%,63% 62%,50% 100%,37% 63%,0 50%,38% 38%);width:clamp(10px,4cqw,23px);height:clamp(10px,4cqw,23px)}:host([data-style="Naruto"]) .stage::after{content:"";position:absolute;left:4%;top:12%;width:89%;height:1px;background:#c66b3a77;transform:rotate(-12deg);box-shadow:7px 11px 0 #dfab5a22}
      :host([data-style="Haikyuu"]) .scene-art i{width:clamp(5px,2cqw,11px);height:clamp(15px,7cqh,38px);background:linear-gradient(90deg,#e6b881 45%,#d07c4933 47%);clip-path:polygon(50% 0,100% 37%,83% 73%,49% 100%,0 38%)}:host([data-style="Haikyuu"]) .stage::before{content:"";position:absolute;left:5%;right:5%;top:19%;height:27%;border-top:1px solid #e4ac6d88;border-radius:50%;transform:rotate(-15deg)}
      :host([data-iteration="1"]) .scene-word{color:#e8e4df!important;text-shadow:none!important;-webkit-text-stroke:0!important}:host([data-iteration="1"]) .scene-word::before,:host([data-iteration="1"]) .scene-word::after,:host([data-iteration="1"]) .scene-word span{background:none!important;box-shadow:none!important;border:0!important}
      :host([data-iteration="1"]) .scene-art,:host([data-iteration="2"]) .scene-art{display:none!important}:host([data-iteration="1"]) .stage::before,:host([data-iteration="1"]) .stage::after,:host([data-iteration="2"]) .stage::before,:host([data-iteration="2"]) .stage::after{display:none!important}
      :host([data-iteration="3"]) .scene-art::after,:host([data-iteration="3"]) .scene-art i{display:none!important}:host([data-iteration="4"]) .scene-art i{display:none!important}
      :host([data-iteration="1"]) .line{font-weight:450;color:#99929d}:host([data-iteration="2"]) .line{font-weight:550}:host([data-iteration="1"]) .word,:host([data-iteration="2"]) .word{background:none;-webkit-text-fill-color:currentColor}:host([data-iteration="4"]) .line.active{color:var(--primary)}
      :host([data-untimed]) .line{white-space:pre-wrap;color:#ddd7e4;font-size:clamp(17px,4.7cqw,28px);font-weight:550;letter-spacing:normal;min-height:1.35em}:host([data-untimed]) .line:empty{margin-bottom:.5em}:host([data-untimed]) .lines{padding-top:12px;mask-image:none}
      :host([data-untimed][data-style="Punk Rocker"]) .line{font-family:Impact,"Arial Black","Hiragino Kaku Gothic ProN",sans-serif;color:#edddba;letter-spacing:.015em}
      :host([data-untimed][data-style="Michael Jackson"]) .line{font-family:Georgia,"Hiragino Mincho ProN",serif;font-style:italic;color:#eee5cf}
      :host([data-untimed][data-style="Blue Lock"]) .line{font-family:Impact,"Hiragino Kaku Gothic ProN",sans-serif;color:#c7e9ff}
      :host([data-untimed][data-style="Fullmetal Alchemist"]) .line{font-family:Georgia,"Hiragino Mincho ProN",serif;color:#e8d8ba}
      :host([data-untimed][data-style="Naruto"]) .line,:host([data-untimed][data-style="Divide Ink"]) .line{font-family:"Marker Felt","Noteworthy","Hiragino Kaku Gothic ProN",cursive;color:#f1d8bd}
      :host([data-untimed][data-style="Haikyuu"]) .line{font-family:"Avenir Next Condensed","Hiragino Kaku Gothic ProN",sans-serif;color:#eacfac}
      .source-label{font-weight:400;overflow-wrap:anywhere;font-size:10px;max-width:100%}
      .theme-motif{position:absolute;inset:0;z-index:0;pointer-events:none;opacity:.73;background-size:100% 100%;background-position:center;background-repeat:no-repeat}
      :host([data-iteration="1"]) .theme-motif,:host([data-iteration="2"]) .theme-motif{display:none}:host([data-iteration="3"]) .theme-motif{clip-path:inset(0 40% 0 0);opacity:.52}:host([data-iteration="4"]) .theme-motif{opacity:.62}
      :host([data-iteration="5"][data-style="Spider-Verse"]) .theme-motif{transform-origin:84% 0;animation:motif-swing 5s ease-in-out infinite}:host([data-iteration="5"][data-style="Michael Jackson"]) .theme-motif,:host([data-iteration="5"][data-style="Blue Lock"]) .theme-motif,:host([data-iteration="5"][data-style="Fullmetal Alchemist"]) .theme-motif{animation:motif-glow 4s ease-in-out infinite}:host([data-iteration="5"][data-style="Naruto"]) .theme-motif,:host([data-iteration="5"][data-style="Haikyuu"]) .theme-motif{animation:motif-drift 5s ease-in-out infinite}
      :host([data-playing="false"]) .theme-motif,:host([data-visible="false"]) .theme-motif{animation-play-state:paused}
      @keyframes motif-swing{0%,100%{transform:rotate(-.45deg)}50%{transform:rotate(.45deg)}}@keyframes motif-glow{0%,100%{opacity:.65}50%{opacity:.8}}@keyframes motif-drift{0%,100%{transform:translateY(-1px)}50%{transform:translateY(1px)}}
      @media(prefers-reduced-motion:reduce){.theme-motif{animation:none!important}}
      :host([data-style="Stacked Type"]) .scene-word{font-weight:950;text-transform:uppercase;letter-spacing:-.075em;line-height:.82}:host([data-style="Stacked Type"]) .current{color:var(--accent)}
      :host([data-style="Waveform"]) .scene-word{letter-spacing:-.02em;font-weight:750}:host([data-style="Waveform"]) .scene-word span{will-change:transform;transition:color .15s}:host([data-style="Waveform"]) .current{color:var(--accent);text-shadow:0 0 22px color-mix(in srgb,var(--accent) 35%,transparent)}:host([data-style="Waveform"]) .stage::before{top:50%;transform:none;opacity:.2}:host([data-style="Waveform"]) .stage::after{content:"";position:absolute;left:16%;right:16%;bottom:14%;height:28px;background:repeating-linear-gradient(90deg,var(--accent) 0 2px,transparent 2px 9px);mask-image:radial-gradient(ellipse,#000,transparent 70%);opacity:.3;pointer-events:none}
      :host([data-playing="false"]) .stage::before,:host([data-playing="false"]) .stage::after{animation-play-state:paused}
      @keyframes ripple{0%{transform:translate(-50%,-50%) scale(.12);opacity:.8}100%{transform:translate(-50%,-50%) scale(1.5);opacity:0}}
      @media(prefers-reduced-motion:reduce){.scene-word,.edge{transition:opacity .12s,color .12s;will-change:auto}.stage::before,.stage::after{animation:none!important}}

      /* Four original art directions: transparent canvas, focal typography,
         six unequal perimeter motifs and cue motion independent of panel layout. */
      .refinement-art{position:absolute;inset:0;pointer-events:none;z-index:0;display:none}
      :host([data-expressive]) .refinement-art{display:block}
      :host([data-expressive]) .theme-motif,:host([data-expressive]) .scene-art{display:none!important}
      .refinement-art i{display:block;position:absolute;width:var(--motif-size);height:var(--motif-size);background:var(--motif-image) center/contain no-repeat;opacity:.43;transform:translate(-50%,-50%);transition:opacity .25s;animation:refined-drift 6s ease-in-out infinite}
      .refinement-art i[hidden]{display:none}.refinement-art i:first-child{opacity:.68;animation-duration:7s}
      :host([data-playing="false"]) .refinement-art i,:host([data-visible="false"]) .refinement-art i{animation-play-state:paused}
      :host([data-expressive]) .scene-word{z-index:2}:host([data-expressive]) .scene-word.current{z-index:10}
      :host([data-style="Punk Rocker"]) .scene-word.current{z-index:10}
      :host([data-style="Punk Rocker"]) .scene-word.retired{z-index:0!important}
      :host([data-expressive][data-style="Spider-Verse"]) .current-line::before{background:transparent;outline:0}
      :host([data-expressive][data-lettering][data-style="Spider-Verse"]) .current{color:#fff6dc;text-shadow:3px 2px 0 #ed315b,-3px -1px 0 #32d5e5;-webkit-text-stroke:.6px #211829}
      :host([data-expressive][data-lettering][data-style="Blue Lock"]) .current{color:#f0fbff;text-shadow:4px 1px 0 #116ce4,-3px -1px 0 #42d9ff;-webkit-text-stroke:.5px #8fe7ff}
      :host([data-expressive][data-lettering][data-style="Fullmetal Alchemist"]) .current{color:#fff0ca;text-shadow:0 1px 0 #583720,0 0 10px #e5a14c28;-webkit-text-stroke:.3px #f7cb82}
      :host([data-expressive][data-lettering][data-style="Punk Rocker"]) .scene-word span{display:inline-block;line-height:1.1;font-weight:900;vertical-align:middle;background:#edcf64;color:#171620;padding:.025em .065em;margin:0 .02em;clip-path:polygon(0 4%,15% 2%,29% 5%,44% 0,57% 3%,74% 1%,94% 0,100% 89%,83% 96%,64% 93%,42% 100%,22% 96%,4% 99%);box-shadow:none}
      :host([data-expressive][data-lettering][data-style="Punk Rocker"]) .scene-word span:nth-child(3n){font-family:Georgia,serif;background:#d9433f;color:#fff1cc}
      :host([data-expressive][data-lettering][data-style="Punk Rocker"]) .scene-word span:nth-child(4n){font-family:"Helvetica Neue",sans-serif;background:#38aeba;color:#151922}
      :host([data-expressive][data-lettering][data-style="Punk Rocker"]) .scene-word span:nth-child(5n){background:#191a21;color:#eeddb7}
      :host([data-expressive][data-lettering][data-style="Punk Rocker"]) .scene-word span:nth-child(6n+2){font-family:Georgia,serif;text-transform:lowercase}
      :host([data-expressive][data-cue-motion]) .current span{animation:cue-letter .44s cubic-bezier(.18,.9,.25,1) both;animation-delay:calc(var(--letter-i,0)*13ms)}
      :host([data-expressive][data-cue-motion][data-style="Punk Rocker"]) .current span{animation-name:paper-land;animation-duration:.54s}
      :host([data-expressive][data-cue-detail]) .current::after{content:"";position:absolute;left:0;right:0;bottom:-.14em;height:2px;background:linear-gradient(90deg,var(--accent),var(--primary));transform-origin:left;transform:scaleX(var(--word-progress));opacity:.8}
      :host([data-expressive][data-signature]) .current::before{content:"";position:absolute;left:-.22em;top:-.14em;width:.16em;height:.16em;background:var(--accent);clip-path:polygon(50% 0,64% 34%,100% 50%,64% 64%,50% 100%,36% 64%,0 50%,36% 36%);opacity:.9}
      @keyframes refined-drift{0%,100%{transform:translate(-50%,-50%) rotate(-3deg)}50%{transform:translate(-50%,-53%) rotate(3deg)}}
      @keyframes cue-letter{0%{translate:0 .12em;scale:.86 1.14}60%{translate:0 -.025em;scale:1.025 .985}100%{translate:0 0;scale:1}}
      @keyframes paper-land{0%{translate:0 -.34em;scale:1.05 .82;rotate:-7deg}62%{translate:0 .035em;scale:.98 1.04;rotate:2deg}100%{translate:0 0;scale:1;rotate:0deg}}
      @media(prefers-reduced-motion:reduce){.refinement-art i{animation:none!important}.current span{animation:none!important}}
      :host([data-direction="phrase-comic"]) .scene-word::before,:host([data-direction="phrase-comic"]) .scene-word.current::before{background:transparent!important;border:0!important}
      :host([data-direction="phrase-comic"]) .composition-art::before,:host([data-direction="phrase-comic"]) .composition-art::after{display:none}
      .composition-art{position:absolute;inset:0;pointer-events:none;z-index:0}.composition-art[hidden]{display:none}.composition-art .caption{display:none}.caption[hidden]{display:none!important}
      :host([data-composed]) .scene-word.current{z-index:10}:host([data-composed]) .scene-word.retired{z-index:0!important}
      :host([data-composed][data-style="Spotlight"]) .composition-art::before{content:"";position:absolute;left:13%;right:13%;top:34%;height:32%;border:1px solid color-mix(in srgb,var(--primary) 25%,transparent);border-radius:50%;background:radial-gradient(ellipse,color-mix(in srgb,var(--primary) 8%,transparent),transparent 72%)}
      :host([data-composed][data-style="Spotlight"]) .caption{display:block;position:absolute;top:7%;left:10%;right:10%;text-align:center;font:400 clamp(11px,3.7cqw,26px)/1.3 system-ui;color:var(--primary);opacity:.42;overflow-wrap:anywhere;margin:0}
      :host([data-composed][data-style="Spotlight"]) .caption:last-child{top:auto;bottom:7%;opacity:.22}
      :host([data-composition="3"][data-style="Spotlight"]) .composition-art::after{content:"";position:absolute;left:50%;top:50%;width:min(66cqw,59cqh);aspect-ratio:1;border:2px dashed color-mix(in srgb,var(--accent) 40%,transparent);border-radius:50%;transform:translate(-50%,-50%) rotate(calc(var(--word-progress)*12deg));opacity:.6}
      :host([data-composed][data-style="Blue Lock"]) .scene-word{font-style:normal;letter-spacing:.01em}
      :host([data-composition="3"][data-style="Blue Lock"]) .composition-art::before{content:"";position:absolute;left:8%;right:8%;top:67%;height:19%;border:1px solid #3dbfff66;background:linear-gradient(90deg,transparent 49.8%,#3dbfff66 50% 50.2%,transparent 50.4%)}
      :host([data-composition="3"][data-style="Blue Lock"]) .composition-art::after{content:"";position:absolute;left:33%;right:33%;top:13%;height:3px;background:repeating-linear-gradient(90deg,#4fcaffbb 0 7%,transparent 8% 12%);transform:scaleX(calc(.3 + var(--word-progress)*.7));transform-origin:left}
      :host([data-composed][data-style="Spider-Verse"]) .scene-word{font-style:normal}
      :host([data-composed][data-style="Spider-Verse"]) .scene-word::before{content:"";position:absolute;inset:-.2em -.3em;z-index:-1;background:#df416c13;border:1px solid #f07d9a88;clip-path:polygon(1% 5%,97% 0,100% 94%,0 100%)}
      :host([data-composed][data-style="Spider-Verse"]) .scene-word.current::before{width:auto;height:auto;left:-.3em;right:-.3em;top:-.2em;bottom:-.2em;background:#df416c13;clip-path:polygon(1% 5%,97% 0,100% 94%,0 100%)}
      :host([data-composition="3"][data-style="Spider-Verse"]) .composition-art::before{content:"";position:absolute;left:5%;right:5%;top:60%;height:1px;background:#ce859c66}
      :host([data-composition="3"][data-style="Spider-Verse"]) .composition-art::after{content:"";position:absolute;left:50%;top:65%;bottom:5%;width:1px;background:#ce859c66}
      :host([data-composed][data-style="Fullmetal Alchemist"]) .refinement-art i:first-child{opacity:.28}
      :host([data-composed][data-style="Fullmetal Alchemist"]) .stage::before{display:none}
      :host([data-composition="3"][data-style="Fullmetal Alchemist"]) .composition-art::after{content:"";position:absolute;left:50%;top:50%;width:min(64cqw,68cqh);aspect-ratio:1;border:1px dashed #e6b57a55;border-radius:50%;transform:translate(-50%,-50%)}
      :host([data-composition="3"][data-style="Haikyuu"]) .composition-art{background:linear-gradient(transparent 28%,#e6b88125 28.3% 28.6%,transparent 28.9% 68%,#e6b88125 68.3% 68.6%,transparent 68.9%)}
      :host([data-composition="3"][data-style="Naruto"]) .composition-art{background:linear-gradient(-2deg,transparent 27%,#e8a06420 28% 28.6%,transparent 29% 70%,#e8a06420 71% 71.6%,transparent 72%)}
      .performance-art{position:absolute;inset:0;pointer-events:none;z-index:1}.performance-art[hidden],.performance-art i[hidden]{display:none}.performance-art i{position:absolute;inset:0;display:block;background:var(--accent);mask:var(--stage-image) center/100% 100% no-repeat;opacity:.25}.performance-art i:nth-child(2n){background:var(--primary)}.performance-art i:first-child{opacity:.6}
      :host([data-direction="phrase-comic"]) .performance-art i:first-child{background:color-mix(in srgb,var(--accent) 70%,var(--primary));opacity:.65}
      :host([data-style="Blue Lock"]) .performance-art i:first-child,:host([data-style="Blue Lock"]) .performance-art i:nth-child(2){inset:auto;left:0;top:0;width:clamp(20px,4cqw,38px);height:clamp(20px,4cqw,38px);background:#e7f8ff;opacity:.95;mask-size:100% 100%;will-change:transform}
      :host([data-style="Blue Lock"]) .performance-art i:nth-child(2){width:clamp(22px,5cqw,48px);height:clamp(15px,3cqw,26px);background:var(--accent);opacity:.7}
      :host([data-direction="theatre"]) .scene-word{font-style:normal;font-family:Didot,Georgia,serif;text-transform:uppercase;font-weight:650;letter-spacing:.02em}
      :host([data-direction="theatre"]) .performance-art i{background:#e8cd8c}:host([data-direction="theatre"]) .performance-art i:nth-child(4){opacity:.08}:host([data-direction="theatre"]) .performance-art i:nth-child(3),:host([data-direction="theatre"]) .performance-art i:nth-child(5){opacity:.12}
      :host([data-direction="theatre"]) .current{color:#fff2cb;text-shadow:0 1px 0 #5d421f,0 0 12px #e7c98530}
      :host([data-style="Fullmetal Alchemist"][data-cue-motion]) .current{background-image:linear-gradient(90deg,var(--accent) calc(var(--word-progress)*100%),#fff0ca calc(var(--word-progress)*100%));background-clip:text;-webkit-background-clip:text;color:transparent;text-shadow:none}
      :host([data-style="Fullmetal Alchemist"]) .performance-art i:nth-child(6),:host([data-style="Fullmetal Alchemist"]) .performance-art i:nth-child(7){animation:stage-seal 28s linear infinite;transform-origin:50% 50%}:host([data-style="Fullmetal Alchemist"]) .performance-art i:nth-child(7){animation-direction:reverse}
      :host([data-playing="false"]) .performance-art i,:host([data-visible="false"]) .performance-art i{animation-play-state:paused}
      @keyframes stage-seal{to{transform:rotate(360deg)}}@media(prefers-reduced-motion:reduce){.performance-art i{animation:none!important;will-change:auto}}
      :host([data-scene-dry][data-style="Divide Ink"]) .paint-art::before{content:var(--ghost-stanza);position:absolute;left:8%;top:1%;font:300 76cqh/1 "Noteworthy","Marker Felt",cursive;color:#e5f3ef;opacity:.055;transform:rotate(-4deg)}
      .paint-art{position:absolute;inset:0;pointer-events:none;z-index:0}.paint-art i{position:absolute;background:#030506;mask:url("${brushMask}") center/100% 100% no-repeat;opacity:.94}.paint-art i[hidden]{display:none}
      :host([data-scene-enhanced][data-style="Divide Ink"]) .current-line::before,:host([data-scene-enhanced][data-style="Divide Ink"]) .current-line::after{display:none}
      :host([data-scene-enhanced][data-style="Divide Ink"]) .scene-word span:nth-child(3n){display:inline-block;transform:rotate(-2deg) translateY(.035em)!important}
      :host([data-scene-enhanced][data-style="Divide Ink"]) .scene-word span:nth-child(4n){display:inline-block;transform:rotate(3deg) translateY(-.025em)!important}
      .loop-art{position:absolute;inset:0;pointer-events:none;z-index:1;overflow:hidden}.loop-art i{position:absolute;left:0;top:0;display:block;mask:var(--actor-image) center/contain no-repeat;background:var(--accent);transform-origin:center;will-change:transform}.loop-art i[hidden]{display:none}.loop-art i:nth-child(2n){background:var(--primary)}
      :host([data-style="Spider-Verse"]) .loop-art i{transform-origin:50% 0%;background:#c4dfe8}
      :host([data-scene-enhanced][data-style="Divide Ink"]) .scene-word{font-family:"Noteworthy","Marker Felt",cursive!important;font-weight:300!important;letter-spacing:.14em;-webkit-text-stroke:0}
      :host([data-scene-enhanced][data-style="Divide Ink"]) .current{color:#eff7f5;text-shadow:1px 1px 0 #f4f4e633}
      :host([data-scene-enhanced][data-style="Naruto"]) .scene-word{font-family:"Chalkduster","Marker Felt",cursive!important;font-weight:900!important;letter-spacing:.035em;text-shadow:2px 2px 0 #5e281b,-1px 0 #e3b47b}
      :host([data-scene-enhanced][data-style="Fullmetal Alchemist"]) .scene-word{font-family:Copperplate,Georgia,serif!important;font-weight:700!important}
      :host([data-scene-enhanced][data-style="Fullmetal Alchemist"]) .current{-webkit-text-stroke:.6px #f8cf87;text-shadow:0 1px 0 #502c1b,0 0 12px #e7a15c44}
      :host([data-scene-enhanced][data-style="Michael Jackson"]) .scene-word{font-family:"Phosphate","Copperplate",Georgia,serif!important;font-weight:400!important;letter-spacing:.035em;color:#ecd39e}
      :host([data-scene-enhanced][data-style="Sharks"]) .scene-word{font-family:"Avenir Next Condensed","Arial Narrow",sans-serif!important;font-weight:200!important;letter-spacing:.13em}
      :host([data-scene="10"][data-style="Naruto"]) .current{filter:drop-shadow(0 0 5px #e8823933)!important}
      :host([data-scene="10"][data-style="Divide Ink"]) .current::after{content:"";display:block;position:absolute;bottom:-.12em;left:0;right:0;height:.06em;background:currentColor;mask:url("${brushMask}") center/100% 100%;transform:scaleX(calc(.4 + var(--word-progress)*.6));transform-origin:left}
      :host([data-scene="10"][data-style="Michael Jackson"]) .current{color:#fff1c8;text-shadow:0 0 10px #e0b35e55,1px 2px 0 #4d3423}
      :host([data-scene="10"][data-style="Sharks"]) .current{color:color-mix(in srgb,var(--accent) 35%,#f4fcff);text-shadow:0 0 14px #a5d4e13a}:host([data-scene="10"][data-style="Sharks"]) .current::after{content:"";display:block;position:absolute;inset:auto 0 -.18em;height:1px;background:var(--accent);opacity:.65;transform:scaleX(var(--word-progress));transform-origin:left}
      :host([data-playing="false"]) .stage *,:host([data-visible="false"]) .stage *,:host([data-playing="false"]) .stage::before,:host([data-playing="false"]) .stage::after{animation-play-state:paused!important}
      :host([data-reduced-motion="true"]) .stage *,:host([data-reduced-motion="true"]) .stage::before,:host([data-reduced-motion="true"]) .stage::after{animation:none!important}
      :host([data-playing="false"]) .current span,:host([data-visible="false"]) .current span{animation-play-state:paused!important}
      :host([data-reduced-motion="true"]) .current span{animation:none!important}
      :host([data-reduced-motion="true"]) .refinement-art i,:host([data-reduced-motion="true"]) .performance-art i{animation:none!important}:host([data-reduced-motion="true"]) .scene-word,:host([data-reduced-motion="true"]) .edge{transition:opacity .06s,color .10s!important}:host([data-reduced-motion="true"]) .loop-art i{will-change:auto}
      @media(prefers-reduced-motion:reduce){.loop-art i{will-change:auto}.scene-word.current{transition:opacity .06s,color .10s!important}}
      .word-art{position:absolute;inset:0;pointer-events:none;z-index:1;overflow:hidden}.word-art[hidden],.word-art i[hidden]{display:none}.word-art i{position:absolute;left:0;top:0;display:block;background:var(--accent);mask-position:center;mask-repeat:no-repeat;mask-size:contain;will-change:transform,opacity}.word-art i:nth-child(2n){background:var(--primary)}
      :host([data-style="Sunflower"]) .scene-word.current{z-index:10}
      :host([data-word-paint]) .scene-word.current{color:var(--ink)!important;text-shadow:none!important;z-index:10}
      :host([data-word-paint]) .scene-word.current::before{content:""!important;display:block!important;position:absolute!important;inset:-.12em -.2em!important;width:auto!important;height:auto!important;z-index:-1!important;background:var(--accent)!important;opacity:1!important;clip-path:none!important;mask:url("${brushMask}") center/100% 100% no-repeat!important;transform:rotate(-1deg);border:0!important}
      :host([data-word-paint]) .scene-word.current::after{display:none!important;content:none!important}
      :host([data-word-paint]) .paint-art i{display:none}
      :host([data-word-paint][data-word-fray]) .scene-word.current::before{inset:-.16em -.28em!important;transform:rotate(-1.8deg)}
      :host([data-word-paint][data-word-finish]) .scene-word.current::before{inset:-.22em -.28em!important;transform:rotate(-.7deg)}
      :host([data-word-paint][data-word-art-texture]) .scene-word.current::before{background:repeating-linear-gradient(0deg,var(--accent) 0 3px,color-mix(in srgb,var(--accent) 86%,transparent) 3px 3.8px,var(--accent) 3.8px 6px)!important}
      :host([data-new-word-art]) .loop-art{visibility:hidden}
      :host([data-new-word-art][data-style="Punk Rocker"]) .refinement-art{display:none}
      :host([data-style="Punk Rocker"][data-word-art="10"]) .word-art i:first-of-type{filter:drop-shadow(1px 1px 0 #121b31)}
      :host([data-style="Sunflower"]) .word-art i{background:#efb849}:host([data-style="Sunflower"]) .word-art i:nth-child(2n){background:#ef537c}:host([data-style="Sunflower"]) .word-art i:nth-child(3n){background:#5bc9df}
      :host([data-reduced-motion="true"]) .word-art i{will-change:auto}

      :host([data-short]) .brand,:host([data-short]) .foot{display:none}:host([data-short]) .header{padding:8px;gap:6px}:host([data-short]) .meta{padding:6px 0}:host([data-tiny]) .meta{display:none}:host([data-tiny]) .body{padding-bottom:4px}
      @media(prefers-reduced-motion:reduce){.line{transition:none}} @container(max-width:360px){.header{padding:10px;gap:6px}.brand{display:none}.style-picker{min-width:0;flex:1}select{max-width:100%;min-width:0;width:100%}.switch button{padding:5px 8px}.header .switch{flex:none}}
    `;
    shadow.append(style);
    const header = element("div", "header");
    const brand = element("div", "brand");
    const mark = element("span", "mark"); mark.setAttribute("aria-hidden", "true");
    for (let i = 0; i < 4; i++) mark.append(element("i"));
    brand.append(mark, element("span", "", "Mac Beats"));
    const controls = element("div", "switch"); controls.setAttribute("role", "radiogroup");
    controls.setAttribute("aria-label", "Lyrics display");
    for (const [value, title] of [["default", "Default"], ["macBeats", "Mac Beats"]]) {
      const button = element("button", "", title); button.type = "button";
      button.setAttribute("role", "radio"); button.dataset.mode = value;
      button.addEventListener("click", () => void chooseMode(value));
      button.addEventListener("keydown", event => {
        if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(event.key)) return;
        event.preventDefault();
        const next = event.key === "Home" ? "default" : event.key === "End" ? "macBeats" : value === "default" ? "macBeats" : "default";
        buttons.find(item => item.dataset.mode === next)?.focus();
        void chooseMode(next);
      });
      buttons.push(button); controls.append(button);
    }
    const picker = element("label", "style-picker", "Style");
    styleSelect = element("select"); styleSelect.setAttribute("aria-label", "Mac Beats lyric style");
    for (const name of protocol.styles) { const option = element("option", "", name); option.value = name; styleSelect.append(option); }
    styleSelect.addEventListener("change", () => void chooseStyle(styleSelect.value)); picker.append(styleSelect);
    textModeButton = element("button", "reading-toggle", "Original ⇄"); textModeButton.type = "button";
    textModeButton.setAttribute("aria-pressed", "false");
    textModeButton.addEventListener("click", () => void chooseTextMode(lyricTextMode === "original" ? "romanized" : "original"));
    header.append(brand, controls, picker, textModeButton);
    const body = element("div", "body");
    const meta = element("div", "meta"); badge = element("span", "badge"); sourceLabel=element("span","source-label");readingLabel=element("span","reading-origin");meta.append(badge,sourceLabel,readingLabel);
    message = element("div", "state"); message.setAttribute("role", "status");
    scroller = element("div", "lines"); scroller.setAttribute("role", "region");
    scroller.setAttribute("aria-label", "Mac Beats synced lyrics"); scroller.tabIndex = 0;
    for (const event of ["wheel", "touchstart", "pointerdown", "keydown"]) scroller.addEventListener(event, () => { userScrolledAt = performance.now(); }, {passive: true});
    stage = element("div", "stage"); stage.setAttribute("role", "region"); stage.setAttribute("aria-label", "Animated Mac Beats lyrics"); stage.hidden = true;
    const art = element("div", "scene-art"); art.setAttribute("aria-hidden", "true");
    for(let i=0;i<12;i++){const mark=element("i");mark.style.setProperty("--i",String(i));mark.style.setProperty("--column",String(i%4));mark.style.setProperty("--row",String(Math.floor(i/4)));art.append(mark);}stage.append(art);
    const motif=element("div","theme-motif");motif.setAttribute("aria-hidden","true");stage.append(motif); const refinements=element("div","refinement-art");refinements.setAttribute("aria-hidden","true");for(let i=0;i<6;i++)refinements.append(element("i"));stage.append(refinements);const composition=element("div","composition-art");composition.setAttribute("aria-hidden","true");composition.append(element("p","caption"),element("p","caption"));stage.append(composition);const paintArt=element("div","paint-art");paintArt.setAttribute("aria-hidden","true");for(let i=0;i<3;i++)paintArt.append(element("i"));stage.append(paintArt);const loopArt=element("div","loop-art");loopArt.setAttribute("aria-hidden","true");for(let i=0;i<9;i++)loopArt.append(element("i"));stage.append(loopArt);const wordArt=element("div","word-art");wordArt.setAttribute("aria-hidden","true");for(let i=0;i<10;i++)wordArt.append(element("i"));stage.append(wordArt);const performanceArt=element("div","performance-art");performanceArt.setAttribute("aria-hidden","true");for(let i=0;i<9;i++)performanceArt.append(element("i"));stage.append(performanceArt);
    footNote = element("div", "foot", "Lyrics from your Mac · timing follows this tab");
    body.append(meta, message, scroller, stage, footNote); shadow.append(header, body);
    target.prepend(host);
    if (typeof ResizeObserver !== "undefined") {
      resizeObserver = new ResizeObserver(scheduleLayout);
      for (const node of [target, target.parentElement, header, stage].filter(Boolean)) resizeObserver.observe(node);
    }
    measurePanel();
    renderKey = "";
    requestStatus(); updateState();
  }

  function requestStatus() {
    if (performance.now() - lastRequested < 2000) return;
    lastRequested = performance.now();
    try {
      sendHostMessage({type: "lyricsStatus"}).then(response => {
        if (response?.publication) applyPublication(response.publication);
      }).catch(() => {});
    } catch { /* Extension reload. */ }
  }

  async function chooseMode(value) {
    if (!protocol.mode(value)) return;
    const previous = mode;
    mode = value; modeError = "";
    pendingMode = {mode: value, expires: Date.now() / 1000 + 5};
    updateState();
    try {
      const result = await sendHostMessage({type: "lyricsPreference", mode: value});
      if (!result?.ok) throw new Error(result?.error || "Open Mac Beats to change lyrics mode");
    } catch (error) {
      pendingMode = null; mode = previous;
      modeError = String(error.message || "Refresh this tab to reconnect Mac Beats");
      updateState();
    }
  }

  async function chooseStyle(value) {
    if (!protocol.style(value)) return;
    const previous = visualStyle;
    visualStyle = value; pendingStyle = {style: value, expires: Date.now()/1000+5};
    updateState();
    try {
      const result = await sendHostMessage({type:"lyricsPreference", mode:"macBeats", style:value});
      if (!result?.ok) throw new Error(result?.error || "Open Mac Beats to change style");
    } catch (error) { visualStyle = previous; pendingStyle = null; modeError = String(error.message || "Refresh to reconnect"); updateState(); }
  }
  async function chooseTextMode(value) {
    if (!protocol.textMode(value)) return;
    const previous = lyricTextMode, previousMode = mode;
    lyricTextMode = value; mode = "macBeats"; modeError = "";
    pendingTextMode = {textMode:value, expires:Date.now()/1000+5};
    pendingMode = {mode:"macBeats", expires:Date.now()/1000+5};
    updateState();
    try {
      const result = await sendHostMessage({type:"lyricsPreference", mode:"macBeats", textMode:value});
      if (!result?.ok) throw new Error(result?.error || "Open Mac Beats to change lyric writing");
    } catch(error) {
      lyricTextMode = previous; mode = previousMode; pendingTextMode = pendingMode = null;
      modeError = String(error.message || "Refresh to reconnect Mac Beats"); updateState();
    }
  }
  function inkFor(hex) {
    const rgb = /^#[0-9a-f]{6}$/i.test(hex || "") ? [1,3,5].map(i => parseInt(hex.slice(i,i+2),16)/255) : [1,.5,.67];
    const linear = rgb.map(v => v <= .04045 ? v/12.92 : ((v+.055)/1.055)**2.4);
    return linear[0]*.2126+linear[1]*.7152+linear[2]*.0722 > .179 ? "#111014" : "#ffffff";
  }
  function restoreHandoffIncoming() {
    for (const node of stageNodes.values()) {
      if (node.handoffBaseOpacity !== undefined) node.style.opacity=String(node.handoffBaseOpacity);
      delete node.handoffBaseOpacity;
      node.style.translate=node.style.rotate=node.style.scale="";
      node.classList.remove("handoff-incoming");node.classList.remove("handoff-immediate");
    }
    for(const line of lineNodes)line.classList.remove("handoff-immediate");
    if (scroller) {
      scroller.style.opacity="";scroller.style.transform="";scroller.style.willChange="";scroller.style.position="";scroller.style.zIndex="";scroller.style.clipPath="";
      scroller.removeAttribute("aria-hidden");scroller.removeAttribute("inert");scroller.inert=false;scroller.tabIndex=0;
    }
  }
  function applySimpleVisibility() {
    if (!stage || !scroller || visualStyle!=="Simple") return;
    const symbols=host?.getAttribute("data-rest-kind")==="symbols";
    scroller.hidden=symbols && !restHandoff?.simpleOutgoing;
    stage.hidden=!symbols && !restHandoff?.outgoing;
  }
  function finishRestHandoff() {
    restHandoff?.outgoing?.remove();restHandoff?.motif?.remove();restHandoff=null;
    restoreHandoffIncoming();
    host?.removeAttribute("data-handoff");host?.removeAttribute("data-handoff-progress");
    applySimpleVisibility();
  }
  // One capture at a real presentation boundary, never on ordinary word frames.
  // Copying computed transforms preserves an in-flight pose and avoids default
  // CSS transitions or an old retirement callback mutating the outgoing bank.
  function handoffClone(node) {
    let copy;
    if (typeof node.cloneNode === "function") copy=node.cloneNode(true);
    else {
      copy=node.nodeType===3 ? document.createTextNode(node.textContent) : element(node.tagName||"div",node.className||"");
      if(node.nodeType!==3){if(node.children?.length)for(const child of node.children)copy.append(handoffClone(child));else copy.textContent=node.textContent;}
    }
    if(node.nodeType===3)return copy;
    const source=typeof getComputedStyle==="function" ? getComputedStyle(node):node.style;
    const properties=["transform","translate","rotate","scale","opacity","color","fontSize","fontFamily","fontWeight","fontStyle","letterSpacing","textShadow","backgroundColor","backgroundImage","clipPath","maskImage","width","height","left","top","zIndex"];
    for(const key of properties)if(source?.[key]!==undefined&&source[key]!=="")copy.style[key]=source[key];
    // Native cloneNode has already copied descendants. Freeze their animation
    // state too; this is bounded by the current visible word bank only.
    if(typeof node.cloneNode==="function")for(let i=0;i<(node.children?.length||0);i++){
      const old=copy.children[i];if(old)old.replaceWith?.(handoffClone(node.children[i]));
    }
    copy.removeAttribute?.("id");copy.style.transition="none";copy.style.animation="none";
    for(const name of ["current","current-line","context-line"])if(node.classList.contains(name))copy.classList.add(name);
    copy.classList.remove("retired");copy.classList.add("handoff-retained");
    return copy;
  }
  function startRestHandoff(from,to) {
    // A returning real cue discards the previous outgoing words immediately.
    // Capture only the icons' current mixture, then retire that single bank.
    sampleRestHandoff(performance.now());
    const simpleOutgoing=visualStyle==="Simple"&&from==="timed";
    let outgoing=null;
    if(!simpleOutgoing&&stage){
      const candidates=Array.from(stage.children).filter(node=>node.classList.contains("scene-word")||node.classList.contains("edge"));
      // Only Spotlight's captions are text-attached. Shared field/net/circle
      // artwork remains in its original live hierarchy throughout the handoff.
      if(visualStyle==="Spotlight"){
        const composition=Array.from(stage.children).find(node=>node.className==="composition-art");
        if(composition&&!composition.hidden)for(const caption of composition.children)if(!caption.hidden)candidates.push(caption);
      }
      const visible=candidates.filter(node=>{
        const opacity=typeof getComputedStyle==="function"?Number(getComputedStyle(node).opacity):Number(node.style.opacity??1);
        return Number.isFinite(opacity)&&opacity>.002;
      }).slice(-64);
      if(visible.length){
        outgoing=element("div","handoff-retiring");outgoing.setAttribute("aria-hidden","true");outgoing.setAttribute("inert","");outgoing.inert=true;
        const projection=typeof getComputedStyle==="function"?getComputedStyle(stage):null;
        // Sunflower projects each word through its stage. Reproduce that
        // projection inside the flat retiring bank instead of losing a 3D
        // ancestor when the same glyph matrix is nested one level deeper.
        if(projection?.perspective&&projection.perspective!=="none"){outgoing.style.perspective=projection.perspective;outgoing.style.perspectiveOrigin=projection.perspectiveOrigin;}
        for(const node of visible)outgoing.append(handoffClone(node));
      }
    }
    finishRestHandoff();
    if(!simpleOutgoing&&!outgoing)return;
    const recipe=protocol.handoffRecipe(visualStyle),returning=to==="timed";
    const motif=element("i","handoff-motif");motif.setAttribute("aria-hidden","true");
    const mask='url("data:image/svg+xml,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="'+recipe.path+'"/></svg>')+'")';
    motif.style.maskImage=mask;motif.style.webkitMaskImage=mask;
    if(outgoing){
      outgoing.style.zIndex=returning?"1":"3";stage.append(outgoing);
      // Already-retiring originals have their own legacy timeout. Retain only
      // their immutable copies so that callback cannot interrupt this handoff.
      for(const node of Array.from(stage.children))if(node.classList.contains("scene-word")||node.classList.contains("edge"))node.remove();
    }
    stage.append(motif);
    restHandoff={outgoing,motif,simpleOutgoing,recipe,returning,to,start:performance.now(),duration:1000*(returning?.30:recipe.duration),firstPaint:true};
    if(returning&&visualStyle==="Simple"){scroller.style.position="relative";scroller.style.zIndex="5";}
    if(simpleOutgoing){scroller.setAttribute("aria-hidden","true");scroller.setAttribute("inert","");scroller.inert=true;scroller.tabIndex=-1;scroller.style.willChange="transform,opacity";}
    host.setAttribute("data-handoff",recipe.name);sampleRestHandoff(restHandoff.start);
  }
  function sampleRestHandoff(now,painted=false) {
    const value=restHandoff;if(!value)return;
    const p=Math.min(1,Math.max(0,(now-value.start)/value.duration));
    if(p>=1){finishRestHandoff();return;}
    const e=p*p*p*(p*(p*6-15)+10),[dx,dy,sx,sy,angle]=value.recipe.motion;
    const width=stage?.clientWidth||panelWidth,height=stage?.clientHeight||panelHeight;
    const pose=protocol.handoffPose(value.recipe,p,width,height,value.returning);
    const outgoing=value.simpleOutgoing?scroller:value.outgoing;
    if(outgoing){outgoing.style.opacity=String(pose.opacity);outgoing.style.clipPath=pose.clipPath;outgoing.style.transform=`translate(${pose.x}px,${pose.y}px) rotate(${pose.rotation}deg) skewX(${pose.skew}deg) scale(${pose.scaleX},${pose.scaleY})`;}
    value.motif.style.opacity=String(Math.sin(Math.PI*p)*(value.returning?.30:.50));
    value.motif.style.transform=`translate(-50%,-50%) rotate(${angle*e*2}deg) scale(${.65+e*.65})`;
    if(!value.returning)for(const node of stageNodes.values()){
      if(painted||node.handoffBaseOpacity===undefined)node.handoffBaseOpacity=Number(node.style.opacity||0);
      node.classList.add("handoff-incoming");node.style.opacity=String(node.handoffBaseOpacity*e);
      node.style.translate=`${-dx*width*(1-e)*.35}px ${-dy*height*(1-e)*.35}px`;
      node.style.rotate=`${-angle*(1-e)*.4}deg`;node.style.scale=`${.88+.12*e} ${.94+.06*e}`;
    }
    host?.setAttribute("data-handoff-progress",String(p));applySimpleVisibility();
  }
  function clearStage() { for (const node of stageNodes.values()) node.remove(); for (const edge of stageEdges) edge.remove(); stageNodes.clear(); stageEdges = []; lineLayoutCache = null; }
  function stageWord(index) {
    if (stageNodes.has(index)) return stageNodes.get(index);
    const node = element("div", "scene-word"); node.setAttribute("aria-label", flatWords[index].text);
    if (/\s/.test(flatWords[index].text)) node.textContent = flatWords[index].text;
    else {
      const pieces = typeof Intl?.Segmenter === "function" ? [...new Intl.Segmenter(undefined, {granularity:"grapheme"}).segment(flatWords[index].text)].map(value => value.segment) : Array.from(flatWords[index].text);
      for (const letter of pieces) node.append(element("span", "", letter));
    }
    node.style.opacity = "0"; node.needsEntry = true; stage.append(node); stageNodes.set(index,node); return node;
  }
  function measuredWidth(text, size, family = "system-ui, sans-serif", weight = 750) {
    const uppercase = (visualStyle==="Michael Jackson"&&stylePass()>=2)||["Divide Ink","Sunflower","Spider-Verse","Sharks","Punk Rocker","Blue Lock","Fullmetal Alchemist","Naruto","Haikyuu","JJK"].includes(visualStyle);
    const tiled=visualStyle==="Punk Rocker"&&!/\s/.test(text);
    const mixedCase=tiled&&(publication?.designIteration||5)===5;
    const rawGlyphs=typeof Intl?.Segmenter==="function"?[...new Intl.Segmenter(undefined,{granularity:"grapheme"}).segment(text)].map(value=>value.segment):Array.from(text);
    // Text nodes and their aria-label keep the original spelling. Mirror the
    // per-paper CSS case in measurement so the collage never eats word gaps.
    const glyphs=rawGlyphs.map((glyph,index)=>mixedCase&&index%3===1?glyph.toLocaleLowerCase():uppercase?glyph.toLocaleUpperCase():glyph);
    const measuredText = glyphs.join("");
    const spacing = {"Divide Ink":scenePass()>=2?.14:.11,Sunflower:.035,"Spider-Verse":.005,Sharks:scenePass()>=2?.13:.065,"Punk Rocker":.01,"Michael Jackson":scenePass()>=2?.035:-.025,"Blue Lock":.025,"Fullmetal Alchemist":.06,Naruto:.035,Haikyuu:.02,JJK:.015}[visualStyle] ?? -.045;
    const key = `${visualStyle}|${stylePass()}|${scenePass()}|${mixedCase}|${measuredText}|${size}|${family}|${weight}`;
    if (textMeasurements.has(key)) return textMeasurements.get(key);
    if (measureContext === undefined) {
      const canvas = document.createElement("canvas");
      measureContext = typeof canvas.getContext === "function" ? canvas.getContext("2d") : null;
    }
    if (measureContext) measureContext.font = `${weight} ${size}px ${family}`;
    const fallback=glyph=>size*(/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(glyph)?1:.56);
    const measured=tiled?glyphs.reduce((sum,glyph,index)=>{
      // CSS switches every third odd tile to Georgia. Each glyph also has
      // .06em padding and .015em margin on BOTH sides; include those real
      // paper bounds before packing rows so neighboring words stay separate.
      const glyphSize=size*(stylePass()>=3?punkHeights[index%6]:1);
      const glyphFamily=stylePass()>=3?((index+1)%3===0?"Georgia, serif":(index+1)%4===0?'"Helvetica Neue",sans-serif':(index+1)%6===2?"Georgia, serif":family):family;
      if(measureContext)measureContext.font=`${weight} ${glyphSize}px ${glyphFamily}`;
      return sum+(measureContext?measureContext.measureText(glyph).width:fallback(glyph)*(glyphSize/size))+glyphSize*.17;
    },0):measureContext?measureContext.measureText(measuredText).width:glyphs.reduce((sum,glyph)=>sum+fallback(glyph),0);
    const width = Math.max(size*.2,measured + Math.max(0,glyphs.length-1)*size*spacing);
    if (textMeasurements.size >= 2048) textMeasurements.clear();
    textMeasurements.set(key, width);
    return width;
  }
  // Paginate measured words into readable rows. A narrow panel gets fewer
  // words, rather than an entire sentence scaled down to a tiny single line.
  function horizontalLines(active, width, height) {
    const currentLine = flatWords[active].lineID;
    const currentIndexes = lineIndexes[currentLine] || [active];
    const phrase = visualStyle === "Visual";
    const ink = visualStyle === "Divide Ink", handwritten = ["Divide Ink", "After Hours"].includes(visualStyle);
    const families={"Punk Rocker":'Impact, "Arial Black", serif',"Michael Jackson":'Georgia, "Times New Roman", serif',"Blue Lock":'Impact, "Arial Narrow", sans-serif',"Fullmetal Alchemist":'Georgia, serif',Naruto:'"Marker Felt", "Noteworthy", cursive',Haikyuu:'Impact, "Arial Narrow", sans-serif',JJK:'Georgia, "Hiragino Mincho ProN", serif'};
    const sceneFamily=scenePass()>=2?{"Divide Ink":'"Noteworthy","Marker Felt",cursive',Naruto:'"Chalkduster","Marker Felt",cursive',"Michael Jackson":'"Phosphate","Copperplate",Georgia,serif'}[visualStyle]:null;
    const family = sceneFamily || families[visualStyle] || (handwritten ? '"Noteworthy", "Marker Felt", cursive' : ["Sunflower","Sharks"].includes(visualStyle) ? '"Avenir Next Condensed", "Arial Narrow", sans-serif' : visualStyle === "Spider-Verse" ? 'Impact, "Arial Black", sans-serif' : "system-ui, sans-serif");
    const sceneWeight=scenePass()>=2?{"Divide Ink":300,Naruto:900,"Michael Jackson":400,Sharks:200}[visualStyle]:null;
    const weight = sceneWeight || (visualStyle==="Michael Jackson"&&stylePass()>=2?650:{"Michael Jackson":450,"Blue Lock":850,"Fullmetal Alchemist":550,Naruto:650,Haikyuu:800,JJK:750}[visualStyle] || (visualStyle === "Sharks" ? 300 : visualStyle === "Sunflower" ? 600 : ["Divide Ink","After Hours"].includes(visualStyle) ? 400 : visualStyle === "Spider-Verse" ? 900 : 750));
    const expressive=expressiveStyles.has(visualStyle), pass=stylePass();
    const base = Math.max(12, Math.min(expressive&&pass>=2?64:ink?38:phrase?46:44, width*(expressive&&pass>=2?.092:phrase?.067:.06), height*(expressive&&pass>=2?.19:.15)));
    const wordFactor=index=>visualStyle==="Spider-Verse"&&pass>=2?(index===active?1.06:1):expressive&&pass>=2?(index===active?1.3:.78):1;
    const widthOf=(index,size)=>measuredWidth(flatWords[index].text,size*wordFactor(index),family,weight);
    const iteration=publication?.designIteration||5;
    const maxRows = Math.min(height < 160 ? 1 : height < 300 ? 2 : 3,Math.max(1,iteration-2));
    const perRow = maxRows === 1 ? 8 : 6;
    const wordGap=visualStyle==="Punk Rocker"?.62:.32;
    const safeWidth = Math.max(1, width * .88), gap = base * wordGap;
    const rows = []; let row = [], used = 0;
    for (const index of currentIndexes) {
      const wordWidth = Math.min(safeWidth, widthOf(index,base));
      if (row.length && (used + gap + wordWidth > safeWidth || row.length >= perRow)) { rows.push(row); row = []; used = 0; }
      row.push(index); used += (row.length > 1 ? gap : 0) + wordWidth;
    }
    if (row.length) rows.push(row);
    // Avoid a lone final word taking over an otherwise roomy phrase page.
    // Rebalance only when its preceding neighbor really fits beside it.
    if (rows.length > 1 && rows.at(-1).length === 1 && rows.at(-2).length > 2) {
      const previous = rows.at(-2), last = rows.at(-1), neighbor = previous.at(-1);
      if (widthOf(neighbor,base) + gap + widthOf(last[0],base) <= safeWidth) last.unshift(previous.pop());
    }
    const activeRow = Math.max(0, rows.findIndex(indexes => indexes.includes(active)));
    const page = Math.floor(activeRow / maxRows) * maxRows;
    const key = [visualStyle, iteration, pass, scenePass(), expressive?active:"stable", currentLine, page, width, height].join("|");
    if (lineLayoutCache?.key === key) return lineLayoutCache.layouts;
    const layouts = new Map(), visibleRows = rows.slice(page, page + maxRows);
    const step = base * (expressive?2:1.5);
    function place(indexes, y, context) {
      if (!indexes.length) return;
      const fontSize = base * (context ? .55 : 1);
      const widths = indexes.map(index => Math.min(safeWidth, widthOf(index,fontSize)));
      const spacing = fontSize * wordGap, total = widths.reduce((sum, value) => sum + value, 0) + spacing * (indexes.length - 1);
      const fit = Math.min(1, safeWidth / Math.max(1, total));
      let cursor = -total * fit / 2;
      indexes.forEach((index, slot) => {
        layouts.set(index, {x: cursor + widths[slot] * fit / 2, y, scale: fit, fontSize:fontSize*wordFactor(index), family, weight, row: context});
        cursor += (widths[slot] + spacing) * fit;
      });
    }
    visibleRows.forEach((indexes, rowIndex) => place(indexes, (rowIndex - (visibleRows.length - 1) / 2) * step, 0));
    const spare = 18 - layouts.size;
    if (iteration>1 && height > 145 && spare >= 2) {
      const count = Math.min(maxRows === 3 ? 2 : 5, Math.floor(spare / 2));
      const y = visibleRows.length * step / 2 + base * .6;
      if (y + base * .5 < height * .44) {
        place((lineIndexes[currentLine - 1] || []).slice(-count), -y, -1);
        place((lineIndexes[currentLine + 1] || []).slice(0, count), y, 1);
      }
    }
    lineLayoutCache = {key, layouts};
    return layouts;
  }
  function distinctLayouts(active,width,height) {
    const family={"Blue Lock":'Impact,"Arial Narrow",sans-serif',"Spider-Verse":'Impact,"Arial Black",sans-serif',"Fullmetal Alchemist":scenePass()>=2?'Copperplate,Georgia,serif':'Georgia,serif'}[visualStyle]||"system-ui,sans-serif";
    const base=Math.max(12,Math.min(visualStyle==="Spotlight"?90:82,width*.14,height*.25));
    const layouts=new Map(),put=(index,x,y,size,row,role)=>layouts.set(index,{x,y,scale:1,fontSize:size,family,weight:visualStyle==="Fullmetal Alchemist"?(scenePass()>=2?700:550):850,row,role});
    if(visualStyle==="Spotlight"){put(active,0,0,base*1.12,0,"hero");return layouts;}
    if(visualStyle==="Blue Lock"){
      const line=lineIndexes[flatWords[active].lineID]||[active],start=Math.floor(Math.max(0,line.indexOf(active))/8)*8,indexes=line.slice(start,start+8),gap=base*.16;
      const widths=indexes.map(index=>measuredWidth(flatWords[index].text,base*.31,family,850)),total=widths.reduce((a,b)=>a+b,0)+gap*Math.max(0,indexes.length-1),fit=Math.min(1,width*.82/Math.max(1,total));let cursor=-total*fit/2;
      indexes.forEach((index,slot)=>{put(index,cursor+widths[slot]*fit/2,height*.27,base*.31*fit,1,"strip");cursor+=(widths[slot]+gap)*fit;});put(active,0,-height*.08,base*1.10,0,"hero");return layouts;
    }
    if(visualStyle==="Spider-Verse"&&stylePass()>=2)return horizontalLines(active,width,height);
    if(visualStyle==="Spider-Verse"){
      for(const index of [active-1,active,active+1].filter(i=>i>=0&&i<flatWords.length))put(index,index===active?0:(index<active?-1:1)*width*.23,index===active?-height*.12:height*.27,base*(index===active?1.1:.33),index===active?0:1,index===active?"hero":"panel");return layouts;
    }
    if(visualStyle==="Fullmetal Alchemist"){
      const slots=[[-.28,-.25],[-.28,.25],[.28,-.25],[.28,.25]];
      for(let index=Math.max(0,active-2);index<=Math.min(flatWords.length-1,active+2);index++){
        if(index===active){put(index,0,0,base*1.1,0,"hero");continue;}
        const delta=index-active,slot=slots[delta<0?Math.max(0,Math.min(1,delta+2)):Math.max(2,Math.min(3,delta+1))];put(index,width*slot[0],height*slot[1],base*.34,1,"rune");
      }return layouts;
    }
    const source=horizontalLines(active,width,height),groups=new Map();
    for(const [index,layout]of source){const y=Math.round(layout.y);if(!groups.has(y))groups.set(y,[]);groups.get(y).push([index,{...layout}]);}
    let row=0;for(const entries of groups.values()){
      const lo=Math.min(...entries.map(([index,l])=>l.x-measuredWidth(flatWords[index].text,l.fontSize,l.family,l.weight)*l.scale/2)),hi=Math.max(...entries.map(([index,l])=>l.x+measuredWidth(flatWords[index].text,l.fontSize,l.family,l.weight)*l.scale/2));
      const shift=visualStyle==="Haikyuu"?(row%2?-1:1)*width*.07:row%2?width*.42-hi:-width*.42-lo;
      for(const [index,l]of entries){l.x+=shift;l.role=visualStyle==="Haikyuu"?"court":"banner";layouts.set(index,l);}row++;
    }return layouts;
  }
  function sceneTransform(x,y,angle,scale) {
    return `translate(calc(-50% + ${x}px),calc(-50% + ${y}px)) rotate(${angle}deg) scale(${scale})${visualStyle==="Sunflower"?" perspective(850px) rotateY(-9deg) skewX(-4deg)":""}`;
  }
  function fitProjectedScene(node,width,height,x,y,angle,scale,fallbackBounds) {
    const initialTransform=sceneTransform(x,y,angle,scale);
    if (visualStyle!=="Sunflower" || typeof node.cloneNode!=="function") return {x,y,scale,transform:initialTransform,bounds:fallbackBounds};
    const key=[initialTransform,width,height,node.textMetrics?.key].join("|");
    if (node.projectedGeometry?.key===key) return node.projectedGeometry;
    // A 2D glyph box cannot predict the node's perspective/rotateY/skew plus
    // its parent's perspective. Read the actual projected target on an inert
    // clone, leaving the visible node's in-flight transition untouched.
    const probe=node.cloneNode(true);
    probe.setAttribute("aria-hidden","true");probe.setAttribute("data-mac-beats-geometry-probe","");
    probe.style.setProperty("transition","none","important");probe.style.setProperty("animation","none","important");
    probe.style.setProperty("visibility","hidden","important");probe.style.setProperty("pointer-events","none","important");
    stage.append(probe);
    const stageRect=stage.getBoundingClientRect();
    const marginX=width*.06,marginY=height*.06;
    function readBounds() {
      probe.style.transform=sceneTransform(x,y,angle,scale);
      const rect=probe.getBoundingClientRect();
      if (!(rect.width>0&&rect.height>0&&Number.isFinite(rect.left)&&Number.isFinite(rect.top))) return null;
      return {x:rect.left-stageRect.left,y:rect.top-stageRect.top,width:rect.width,height:rect.height};
    }
    let bounds;
    try {
      for(let attempt=0;attempt<6;attempt++) {
        bounds=readBounds();if(!bounds)break;
        const fit=Math.min(1,(width-2*marginX)/bounds.width,(height-2*marginY)/bounds.height);
        if(fit<.9999){scale*=fit*.995;continue;}
        const dx=bounds.x<marginX?marginX-bounds.x:bounds.x+bounds.width>width-marginX?width-marginX-bounds.x-bounds.width:0;
        const dy=bounds.y<marginY?marginY-bounds.y:bounds.y+bounds.height>height-marginY?height-marginY-bounds.y-bounds.height:0;
        if(Math.abs(dx)<.05&&Math.abs(dy)<.05)break;
        x+=dx;y+=dy;
      }
      bounds=readBounds()||fallbackBounds;
    } finally {probe.remove();}
    const geometry={key,x,y,scale,transform:sceneTransform(x,y,angle,scale),bounds};
    node.projectedGeometry=geometry;return geometry;
  }
  function renderStage(position, lineIndex, wordIndex, media, presentation) {
    if (!stage) return;
    const symbols = presentation.kind === "symbols",kind=symbols?"symbols":"timed";
    const clock=performance.now(),sourcePosition=media.currentTime+publication.timingOffset;
    const age=lastPresentationSample?(clock-lastPresentationSample.clock)/1000:0;
    const rate=Number.isFinite(media.playbackRate)?Math.max(.1,Math.min(16,media.playbackRate)):1;
    const discontinuous=media.seeking || lastPresentationSample&&(age<0||Math.abs(sourcePosition-lastPresentationSample.position)>.8+Math.max(0,age)*rate);
    if(discontinuous){finishRestHandoff();lastPresentationKind="";}
    if(lastPresentationKind&&lastPresentationKind!==kind&&!reducedMotion.matches&&!media.paused&&!playback?.paused&&!playback?.buffering&&document.visibilityState!=="hidden")startRestHandoff(lastPresentationKind,kind);
    lastPresentationKind=kind;lastPresentationSample={clock,position:sourcePosition};
    host.setAttribute("data-rest-kind", presentation.kind);
    host.setAttribute("data-active-word", String(symbols ? -1 : presentation.index));
    host.setAttribute("data-source-active-word", String(presentation.kind === "active" ? presentation.index : -1));
    applySimpleVisibility();
    if (visualStyle === "Simple" && !symbols) {sampleRestHandoff(performance.now());return;}
    const originalWords=flatWords,originalLines=lineIndexes;
    const key=symbols ? "symbols" : "timed";
    if (key !== stagePresentationKey) { clearStage(); stagePresentationKey=key; }
    if (symbols) {
      flatWords=["♫","♪"].map(text=>({text,start:0,end:0,lineID:0,doodleCategory:"music"}));
      lineIndexes=[flatWords.map((_,index)=>index)];
    }
    try { renderStageContent(position,lineIndex,wordIndex,media,presentation,symbols);
      sampleRestHandoff(performance.now(),true);if(restHandoff)restHandoff.firstPaint=false;
    }
    finally { flatWords=originalWords;lineIndexes=originalLines; }
  }
  function renderStageContent(position, lineIndex, wordIndex, media, presentation, resting) {
    const now = reducedMotion.matches ? 0 : position;
    const iteration=publication?.designIteration||5;
    const refinement=iteration>=5&&!reducedMotion.matches;
    const active = resting ? 0 : presentation.index;
    if (active < 0) { for (const node of stageNodes.values()) node.style.opacity = "0"; return; }
    const graph = visualStyle === "Constellation";
    const orbital = ["Orbit","Ripple"].includes(visualStyle);
    const composed=!resting&&composedStyles.has(visualStyle)&&compositionPass()>=2;
    const lineComposition = resting || composed || ["Visual","Divide Ink","Sunflower","Spider-Verse","Sharks","Punk Rocker","Michael Jackson","Blue Lock","Fullmetal Alchemist","Naruto","Haikyuu","JJK"].includes(visualStyle);
    const width = stage.clientWidth, height = stage.clientHeight;
    if (!(width > 0 && height > 0)) return;
    const baseFont = Math.max(12, Math.min(graph ? 26 : 56, width * (graph ? .045 : .085), height * .18));
    const lineLayouts=composed?distinctLayouts(active,width,height):lineComposition?horizontalLines(active,width,height):null;
    let selected;
    if (lineComposition) selected = [...lineLayouts.keys()];
    else if (graph) { const count=[1,5,9,14,18][iteration-1];const start = iteration===5?Math.max(0,Math.floor(active/10)*10-4):Math.max(0,active-Math.floor(count/2)); selected = Array.from({length:count},(_,i)=>start+i).filter(i=>i<flatWords.length); }
    else { const preferredRadius = orbital ? 6 : ["Stacked Type","Cascade","Ribbon"].includes(visualStyle) ? 4 : 2;
      const radius = Math.min(Math.max(0,iteration-1),orbital ? preferredRadius : Math.min(preferredRadius, Math.max(0, Math.floor((height / (baseFont * 1.5) - 1) / 2))));
      selected = Array.from({length:radius*2+1},(_,i)=>active-radius+i).filter(i=>i>=0&&i<flatWords.length); }
    const wanted = new Set(selected);
    for (const [index,node] of stageNodes) if (!wanted.has(index)) {
      node.classList.add("retired"); stageNodes.delete(index); setTimeout(()=>node.remove(), reducedMotion.matches ? 0 : 600);
    }
    const points = [];
    const performanceArt=stage.querySelector?.(".performance-art")||(stage.children&&Array.from(stage.children).find(n=>n.className==="performance-art"));
    if(performanceArt){
      const supported=Object.prototype.hasOwnProperty.call(stageDirections,visualStyle),key=visualStyle+"|"+stylePass();
      performanceArt.hidden=!supported||stylePass()<2;
      if(performanceArt.dataset.key!==key){performanceArt.dataset.key=key;Array.from(performanceArt.children).forEach((item,index)=>{item.hidden=!supported||index>=stylePass()-1;item.style.setProperty("--stage-image",supported?stageMask(stageDirections[visualStyle][index]):"none");item.style.transform="";});}
      if(supported&&visualStyle==="Blue Lock"&&stylePass()>=2){
        const clock=performance.now()/1000,identity=publication?.mediaId+"|"+stageKey,target=resting?Math.max(0,position)*.9:active+Math.min(1,Math.max(0,(position-flatWords[active].start)/Math.max(.01,flatWords[active].end-flatWords[active].start)));
        if(ballIdentity!==identity||Math.abs(target-ballPhase)>8){ballIdentity=identity;ballPhase=target;ballVelocity=0;}
        const dt=Math.min(.05,Math.max(0,clock-ballStamp));ballStamp=clock;
        if(!media.paused&&!playback?.paused&&!reducedMotion.matches){const omega=12,decay=Math.exp(-omega*dt),difference=ballPhase-target,step=(ballVelocity+omega*difference)*dt;ballPhase=target+(difference+step)*decay;ballVelocity=(ballVelocity-omega*step)*decay;}
        const phase=reducedMotion.matches?target:ballPhase,x=width*(.20+.60*(.5+.5*Math.sin(phase*.72))),flight=Math.abs(Math.sin(phase*Math.PI)),y=height*(.87-flight*.13);
        performanceArt.children[0].style.transform=`translate(${x}px,${y}px) translate(-50%,-50%) rotate(${reducedMotion.matches?0:phase*1.4}rad)`;
        performanceArt.children[1].style.transform=`translate(${x-24}px,${height*.89}px) translate(-50%,-50%) rotate(${reducedMotion.matches?0:-.2+Math.sin(phase*Math.PI)*.18}rad)`;
      }
    }
    const currentWord = flatWords[active]; const progress = resting ? 0 : Math.min(1,Math.max(0,(position-currentWord.start)/Math.max(.01,currentWord.end-currentWord.start)));
    if(!resting)stage.style.setProperty("--word-progress",String(progress));
    stage.style.setProperty("--ghost-stanza",JSON.stringify(String(flatWords[active].lineID+1)));
    renderActors(active,progress,width,height,media);renderWordArt(active,width,height,media);
    const compositionArt=stage.querySelector?.(".composition-art")||(stage.children&&Array.from(stage.children).find(n=>n.className==="composition-art"));
    if(compositionArt){compositionArt.hidden=!composedStyles.has(visualStyle)||compositionPass()<2;for(const caption of compositionArt.children)caption.hidden=!composed;const key=visualStyle+"|"+flatWords[active].lineID+"|"+stageKey;if(compositionArt.dataset.key!==key){compositionArt.dataset.key=key;const captions=Array.from(compositionArt.children);setText(captions[0],(lineIndexes[flatWords[active].lineID]||[]).map(i=>flatWords[i].text).join(" "));setText(captions[1],(lineIndexes[flatWords[active].lineID+1]||[]).map(i=>flatWords[i].text).join(" "));}}

    for (const index of selected) {
      const node = stageWord(index), delta=index-active, current=!resting && index===presentation.index;
      let x=0,y=0,scale=current?1:.66,angle=0,alpha=current?1:Math.max(.12,.8-Math.abs(delta)*.22);
      const slot=selected.indexOf(index), lineLayout=lineLayouts?.get(index);
      node.classList.toggle("current-line",lineComposition && lineLayout.row===0);
      node.classList.toggle("context-line",lineComposition && lineLayout.row!==0);
      const role=lineLayout?.role||"",roleChanged=node.dataset.compositionRole!==role;
      if(["Blue Lock","Fullmetal Alchemist"].includes(visualStyle)&&roleChanged){node.style.transition="opacity .07s,color .10s";node.needsEntry=true;}
      else if(roleChanged&&node.style.transition)node.style.transition="";
      node.dataset.compositionRole=role;
      const fontSize = lineComposition ? lineLayout.fontSize : baseFont;
      if(visualStyle!=="Punk Rocker"&&node.paperPass!==undefined){
        Array.from(node.children).forEach(letter=>{letter.style.fontSize="";letter.style.setProperty("--letter-i","0");});delete node.paperPass;node.textMetrics=null;
      }
      if(visualStyle==="Punk Rocker"&&node.paperPass!==stylePass()){
        node.paperPass=stylePass();Array.from(node.children).forEach((letter,k)=>{letter.style.fontSize=(stylePass()>=3?punkHeights[k%6]:1)+"em";letter.style.setProperty("--letter-i",String(k));});node.textMetrics=null;
      }
      node.style.fontSize=`${fontSize}px`;
      node.style.fontFamily=lineLayout?.family || ""; node.style.fontWeight=lineLayout ? String(lineLayout.weight) : "";
      if (lineComposition) {
        x=lineLayout.x; y=lineLayout.y; scale=lineLayout.scale;
        alpha=lineLayout.row ? .38 : current ? 1 : .84;
        if(composed&&visualStyle==="Spotlight"){alpha=1;}
        else if(composed&&visualStyle==="Blue Lock"){alpha=current?1:.32;}
        else if(composed&&visualStyle==="Spider-Verse"){alpha=lineLayout.row?.28:current?1:.82;angle=-1.2;if(stylePass()>=7&&!reducedMotion.matches)y+=Math.sin(now*.5)*.5;}
        else if(composed&&visualStyle==="Fullmetal Alchemist"){alpha=current?1:.34;if(compositionPass()>=3&&!reducedMotion.matches&&!current)y+=Math.sin(now*.25+index)*height*.012;}
        else if(composed&&visualStyle==="Haikyuu"){alpha=lineLayout.row?.28:current?1:.75;angle=-1.5;if(compositionPass()>=3&&!reducedMotion.matches&&current)y-=Math.sin(progress*Math.PI)*Math.min(12,height*.035);}
        else if(composed&&visualStyle==="Naruto"){alpha=lineLayout.row?.25:current?1:.70;angle=Math.sin(index*1.7)*.7;if(compositionPass()>=3&&!reducedMotion.matches)y+=Math.sin(now*.65+index*.6)*Math.min(3,height*.009);}
        else if(visualStyle==="Divide Ink") { angle=lineLayout.row ? 0 : Math.sin(index*2.1)*.6; }
        else if(visualStyle==="Sunflower") { angle=lineLayout.row ? -3 : -4; y += x * -.045; scale*=current?1.02:1; }
        else if(visualStyle==="Spider-Verse") { angle=lineLayout.row ? 0 : -2; scale*=current?1.025:1; }
        else if(visualStyle==="Sharks") { alpha=lineLayout.row ? .32 : current ? 1 : .8; }
        else if(visualStyle==="After Hours") { if(!reducedMotion.matches)y+=Math.sin(now*5+index*.65)*.35; }
        else if(visualStyle==="Michael Jackson") { if(refinement)x+=Math.sin(now*.65)*width*.018;scale*=current?1.025:1; }
        else if(visualStyle==="Punk Rocker") { angle=lineLayout.row?0:Math.sin(index*2.7)*1.3;alpha=lineLayout.row?.28:current?1:.56; }
        else if(visualStyle==="Blue Lock"||visualStyle==="Haikyuu") { angle=lineLayout.row?0:-1.5;scale*=current?1.02:1; }
        else if(visualStyle==="Naruto"||visualStyle==="JJK") { angle=lineLayout.row?0:Math.sin(index*1.7)*.7;if(refinement)y+=Math.sin(now*2+index)*.4; }
        else if(visualStyle==="Fullmetal Alchemist") { alpha=lineLayout.row?.32:current?1:.82; }
        else { if(!reducedMotion.matches)y+=Math.sin(now*2.1+index*.65)*(lineLayout.row?1:3); scale*=current?1.035:1; }
      } else if (graph) {
        x=((Math.sin(index*12.9898)*43758.5453)%1)*width*.34; y=((Math.cos(index*8.233)*19642.349)%1)*height*.28;
        if(current){x=0;y=5;} else {x+=Math.sin(now*.45+index)*3;y+=Math.cos(now*.38+index)*3;}
        scale=current?1.5:.58; alpha=current?1:.58;
      } else if (orbital) {
        if(!current){const a=slot/Math.max(1,selected.length)*Math.PI*2+now*.035;x=Math.cos(a)*width*.33;y=Math.sin(a)*height*.29;}
        scale=current?1:.34;alpha=current?1:.55;
      } else if(visualStyle==="Cascade"){x=Math.sin(delta*.7)*width*.12;y=delta*height*.17;scale=current?1:.65;}
      else if(visualStyle==="Ribbon"){x=delta*width*.21;y=Math.sin(delta*.8+now*.5)*height*.1;scale=current?1:.48;}
      else if(visualStyle==="Stacked Type"){x=(index%2?1:-1)*width*.07;y=delta*height*.18;scale=current?1.22:.82;alpha=Math.abs(delta)>2?.12:.8; if(current)alpha=1;}
      else if(visualStyle==="Spotlight"){x=delta<0?-width*.22:delta>0?width*.24:0;y=delta*height*.23;scale=current?1.18:.33;}
      else { y=delta*height*.23; scale=current?1:.72; if(["Fisheye","Fisheye Visual"].includes(visualStyle)){angle=delta*-.8;scale*=1+Math.cos(delta*.5)*.08;} }
      const naturalWidth = measuredWidth(flatWords[index].text, fontSize, lineLayout?.family || "system-ui, sans-serif", lineLayout?.weight || 800);
      if(!current && iteration===3)alpha*=.78;
      if(refinement&&!lineComposition&&!graph){x+=Math.sin(now*.55+index*.6)*Math.min(2,width*.004);angle+=Math.sin(now*.45+index)*.25;}
      const safeWidth = width * .88, safeHeight = height * .88;
      const wrapped = naturalWidth > safeWidth / Math.max(.1, scale);
      let boxWidth = wrapped ? safeWidth / Math.max(.1, scale) : naturalWidth;
      let boxHeight = fontSize * 1.2 * (wrapped ? Math.ceil(naturalWidth / Math.max(1, boxWidth)) : 1) + (graph ? fontSize * .6 : 0);
      node.style.width = wrapped ? `${boxWidth}px` : "max-content";
      node.style.maxWidth = `${safeWidth / Math.max(.01, scale)}px`;
      // Native line cues may contain an entire sentence or CJK text in one
      // source word. Measure its real wrapped block once per geometry change;
      // summing glyph widths cannot predict browser line breaks or fallback.
      const metricsKey = [fontSize,node.style.fontFamily,node.style.fontWeight,node.style.width,node.style.maxWidth,lineLayout?.row,iteration].join("|");
      if (node.textMetrics?.key !== metricsKey) {
        node.textMetrics = {key:metricsKey,width:node.offsetWidth,height:node.offsetHeight};
      }
      if (node.textMetrics.width > 0 && node.textMetrics.height > 0) {
        boxWidth = node.textMetrics.width;
        boxHeight = Math.max(fontSize * 1.2,node.textMetrics.height) + (graph ? fontSize * .6 : 0);
      }
      const radians = angle * Math.PI / 180;
      const tiltedWidth = Math.abs(Math.cos(radians))*boxWidth + Math.abs(Math.sin(radians))*boxHeight;
      const tiltedHeight = Math.abs(Math.sin(radians))*boxWidth + Math.abs(Math.cos(radians))*boxHeight;
      scale = Math.min(scale, safeWidth / Math.max(1,tiltedWidth), safeHeight / Math.max(1,tiltedHeight));
      const renderedWidth = tiltedWidth * scale, renderedHeight = tiltedHeight * scale;
      x = Math.max(-(safeWidth-renderedWidth)/2, Math.min((safeWidth-renderedWidth)/2, x));
      y = Math.max(-(safeHeight-renderedHeight)/2, Math.min((safeHeight-renderedHeight)/2, y));
      node.classList.toggle("current",current); node.classList.remove("retired");
      const projected=fitProjectedScene(node,width,height,x,y,angle,scale,{x:width/2+x-renderedWidth/2,y:height/2+y-renderedHeight/2,width:renderedWidth,height:renderedHeight});
      x=projected.x;y=projected.y;scale=projected.scale;node.layoutBounds=projected.bounds;
      node.style.opacity=String(alpha); node.style.transform=projected.transform;
      if(restHandoff?.returning&&restHandoff.firstPaint)node.classList.add("handoff-immediate");
      else node.classList.remove("handoff-immediate");
      if(node.needsEntry){if(!restHandoff && !reducedMotion.matches && typeof node.animate === "function")node.animate([{opacity:0},{opacity:alpha}],{duration:Math.max(32,Math.min(140,(flatWords[index].end-flatWords[index].start)*320)),easing:"cubic-bezier(.2,.75,.2,1)"});node.needsEntry=false;}
      node.style.filter="none";
      if(visualStyle==="Waveform") for(let k=0;k<node.children.length;k++)node.children[k].style.transform=`translateY(${reducedMotion.matches?0:Math.sin(now*3.3+index*1.7+k*.55)*(lineLayout?.row?1.2:current?6:3.5)}px) rotate(${reducedMotion.matches?0:Math.sin(now*2+index*1.7+k*.5)*(lineLayout?.row ? .5 : 2)}deg)`;
      else if(visualStyle==="After Hours") for(let k=0;k<node.children.length;k++)node.children[k].style.transform=reducedMotion.matches?"":`translateY(${Math.sin(now*6+index*1.7+k)*.3}px) rotate(${Math.sin(now*4+k)*.35}deg)`;
      else if(visualStyle==="Punk Rocker")for(let k=0;k<node.children.length;k++)node.children[k].style.transform=`translateY(${stylePass()>=3?(punkHeights[k%6]-1)*fontSize*.14:0}px) rotate(${(k%3===2?4:k%2===1?2:-3)+(refinement?Math.sin(now*1.7+k)*.2:0)}deg)`;
      else if(visualStyle!=="Punk Rocker")for(const letter of node.children)letter.style.transform="";
      points.push({x:width/2+x,y:height/2+y});
    }
    const paintArt=stage.querySelector?.(".paint-art")||(stage.children&&Array.from(stage.children).find(n=>n.className==="paint-art"));
    if(paintArt){
      const rows=[];
      if(visualStyle==="Divide Ink"&&scenePass()>=3&&wordArtPass()<2){for(const node of stageNodes.values()){
        if(node.classList.contains("context-line")||!node.layoutBounds)continue;const box=node.layoutBounds;
        let row=rows.find(row=>Math.abs(row.center-(box.y+box.height/2))<box.height*.65);if(!row){row={center:box.y+box.height/2,left:box.x,right:box.x+box.width,top:box.y,bottom:box.y+box.height};rows.push(row);}else{row.left=Math.min(row.left,box.x);row.right=Math.max(row.right,box.x+box.width);row.top=Math.min(row.top,box.y);row.bottom=Math.max(row.bottom,box.y+box.height);}
      }}
      Array.from(paintArt.children).forEach((item,i)=>{const row=rows[i];item.hidden=!row;if(row){const pad=Math.min(width*.025,12);item.style.left=Math.max(0,row.left-pad)+"px";item.style.top=Math.max(0,row.top-7)+"px";item.style.width=Math.min(width,row.right-row.left+pad*2)+"px";item.style.height=(row.bottom-row.top+14)+"px";item.style.clipPath=scenePass()>=9?`inset(0 ${Math.max(0,2-progress*2)}% 0 0)`:"none";}});
    }
    if(graph){
      while(stageEdges.length<points.length-1){const edge=element("div","edge");stage.append(edge);stageEdges.push(edge);}
      stageEdges.forEach((edge,i)=>{if(i>=points.length-1){edge.style.opacity="0";return;}const a=points[i],b=points[i+1],dx=b.x-a.x,dy=b.y-a.y;edge.style.left=`${a.x}px`;edge.style.top=`${a.y}px`;edge.style.width=`${Math.hypot(dx,dy)}px`;edge.style.transform=`rotate(${Math.atan2(dy,dx)}rad)`;edge.style.opacity=".32";});
    }else for(const edge of stageEdges)edge.style.opacity="0";
    host.setAttribute("data-playing",String(!media.paused&&!playback?.paused&&!playback?.buffering));
    if(media.paused||playback?.paused){cancelAnimationFrame(frame);frame=0;}
  }

  function renderLines(value) {
    const key = `${value.revision}|${value.mediaId}`;
    if (renderKey === key) return;
    renderKey = key; activeLine = activeWord = -1; lineNodes = []; wordNodes = [];
    const fragment = document.createDocumentFragment();
    for (const line of value.lines) {
      const node = element("p", "line");
      const nodes = []; let cursor = 0;
      if (!line.words.length) node.textContent = line.text;
      for (const word of line.words) {
        const found = line.text.indexOf(word.text, cursor);
        if (found >= cursor) {
          if (found > cursor) node.append(document.createTextNode(line.text.slice(cursor, found)));
          cursor = found + word.text.length;
        } else if (nodes.length) node.append(document.createTextNode(" "));
        const span = element("span", "word", word.text); nodes.push(span); node.append(span);
      }
      if (line.words.length && cursor < line.text.length) node.append(document.createTextNode(line.text.slice(cursor)));
      fragment.append(node); lineNodes.push(node); wordNodes.push(nodes);
    }
    scroller.replaceChildren(fragment);
    const nextWords = value.lines.flatMap((line, lineID) => (line.words.length ? line.words : [{text:line.text,start:line.start,end:line.end}]).map((word, index) => ({...word, lineID, wordIndex:line.words.length?index:-1, doodleCategory:protocol.wordArtCategory(word.text,line.text,index)})));
    const nextKey = value.mediaId+"|"+nextWords.map(word=>word.lineID+":"+word.text+":"+word.start+":"+word.end).join("|");
    if(nextKey!==stageKey){
      finishRestHandoff();lastPresentationKind="";lastPresentationSample=null;stageKey=nextKey;stagePresentationKey="";clearStage();flatWords=nextWords;lineIndexes=value.lines.map(()=>[]);
      flatWords.forEach((word,index)=>lineIndexes[word.lineID].push(index));
    }
    userScrolledAt = -Infinity;
  }

  function updateState() {
    if (!host || !container) return;
    const now = Date.now() / 1000;
    if (pendingMode && (pendingMode.expires < now || publication?.mode === pendingMode.mode)) pendingMode = null;
    if (!pendingMode && publication) mode = publication.mode;
    if (pendingStyle && (pendingStyle.expires < now || publication?.style === pendingStyle.style)) pendingStyle = null;
    if (pendingTextMode && (pendingTextMode.expires < now || publication?.textMode === pendingTextMode.textMode)) pendingTextMode = null;
    if (!pendingTextMode && publication) lyricTextMode = protocol.textMode(publication.textMode) ? publication.textMode : "original";
    if (textModeButton) {
      const romanized = lyricTextMode === "romanized";
      setText(textModeButton, romanized ? "Romanized ⇄" : "Original ⇄");
      textModeButton.setAttribute("aria-pressed", String(romanized));
      textModeButton.setAttribute("aria-label", romanized ? "Romanized lyrics, Latin letters. Switch to Original" : "Original lyrics. Switch to Latin letters (Romanized)");
      textModeButton.title = romanized ? "Use the original lyric script" : "Use English letters for the original pronunciation. Supplied lyrics first, then local conversion; not an English translation.";
    }
    if (!pendingStyle && publication) visualStyle = protocol.style(publication.style) ? publication.style : "Simple";
    const nextHandoffIdentity=visualStyle+"|"+(publication?.mediaId||"")+"|"+(publication?.palette||[]).join("|");
    const mediaForHandoff=document.querySelector("ytmusic-player video")||document.querySelector("video, audio");
    const handoffAllowed=mode==="macBeats"&&protocol.matchesTrack(publication,playback,now)&&publication.timing!=="untimed"&&!reducedMotion.matches&&document.visibilityState!=="hidden"&&!mediaForHandoff?.paused&&!playback?.paused&&!playback?.buffering;
    if(!handoffAllowed||handoffIdentity!==nextHandoffIdentity){finishRestHandoff();lastPresentationKind="";lastPresentationSample=null;}
    handoffIdentity=nextHandoffIdentity;
    if (styleSelect) { styleSelect.value = visualStyle; styleSelect.disabled = mode === "default"; }
    host.setAttribute("data-style",visualStyle);host.setAttribute("data-reduced-motion",String(reducedMotion.matches));host.setAttribute("data-word-art",String(wordArtPass()));host.toggleAttribute("data-new-word-art",wordArtStyles.has(visualStyle)&&wordArtPass()>=2);host.toggleAttribute("data-word-paint",visualStyle==="Divide Ink"&&wordArtPass()>=2);host.toggleAttribute("data-word-art-texture",wordArtPass()>=9);host.toggleAttribute("data-word-fray",wordArtPass()>=5);host.toggleAttribute("data-word-finish",wordArtPass()>=10);
    host.setAttribute("data-scene",String(scenePass()));host.toggleAttribute("data-scene-dry",scenePass()>=9);host.toggleAttribute("data-scene-enhanced",sceneStyles.has(visualStyle)&&scenePass()>=2);
    const motif=stage?.querySelector?.(".theme-motif") || (stage?.children && Array.from(stage.children).find(node=>node.className==="theme-motif"));
    if(motif&&motif.dataset.style!==visualStyle){motif.style.backgroundImage=themeImages[visualStyle]||"none";motif.dataset.style=visualStyle;}
    host.setAttribute("data-iteration",String(publication?.designIteration||5));
    const pass=stylePass(),expressive=expressiveStyles.has(visualStyle);
    host.setAttribute("data-direction",visualStyle==="Spider-Verse"&&stylePass()>=2?"phrase-comic":visualStyle==="Michael Jackson"&&stylePass()>=2?"theatre":"");
    host.setAttribute("data-composition",String(compositionPass()));host.toggleAttribute("data-composed",composedStyles.has(visualStyle)&&compositionPass()>=2);
    host.setAttribute("data-refinement",String(pass));host.toggleAttribute("data-expressive",expressive);
    host.toggleAttribute("data-lettering",pass>=3);host.toggleAttribute("data-cue-motion",pass>=7&&!reducedMotion.matches);host.toggleAttribute("data-cue-detail",pass>=9);host.toggleAttribute("data-signature",pass>=10);
    const refinedArt=stage?.querySelector?.(".refinement-art") || (stage?.children&&Array.from(stage.children).find(node=>node.className==="refinement-art"));
    if(refinedArt&&refinedArt.dataset.key!==visualStyle+pass+compositionPass()){
      refinedArt.dataset.key=visualStyle+pass+compositionPass();
      const count=expressive?[0,0,0,1,2,3,4,5,5,6][pass-1]:0;
      const placements=[[12,39,24],[86,37,19],[24,80,12],[76,17,17],[14,15,11],[86,82,12]];
      Array.from(refinedArt.children).forEach((item,index)=>{item.hidden=index>=count;let [x,y,size]=placements[index];if(visualStyle==="Fullmetal Alchemist"&&compositionPass()>=2&&index===0){x=50;y=50;size=50;}item.style.left=x+"%";item.style.top=y+"%";item.style.setProperty("--motif-size",`min(${size}cqw,${size*1.5}cqh)`);item.style.setProperty("--motif-image",expressive?expressiveImage(visualStyle,index):"none");});
    }
    for (const button of buttons) {
      const selected = button.dataset.mode === mode;
      button.setAttribute("aria-checked", String(selected)); button.tabIndex = selected ? 0 : -1;
    }
    host.toggleAttribute("data-default", mode === "default");
    const fresh = publication?.expiresAt > now;
    const matching = protocol.matchesTrack(publication, playback, now);
    const ready = matching && publication.status === "ready";
    const sceneReady = matching;
    const untimed=ready&&publication.timing==="untimed";host.toggleAttribute("data-untimed",untimed);
    scroller.setAttribute("aria-label",untimed?"Untimed Mac Beats lyrics":"Mac Beats synced lyrics");
    host.toggleAttribute("data-ready", mode === "macBeats" && sceneReady);
    if (untimed || !sceneReady) { host.removeAttribute("data-rest-kind");host.removeAttribute("data-active-word");host.removeAttribute("data-source-active-word"); }
    // Default lyrics are never removed or restyled: this single scoped marker
    // hides direct native children only while fresh Mac Beats state matches this track.
    if (mode === "macBeats" && sceneReady) container.setAttribute("data-mac-beats-mode", "macBeats");
    else container.removeAttribute("data-mac-beats-mode");
    const palette = publication?.palette || [];
    const accent = palette[1] || (visualStyle === "Constellation" ? "#ffc468" : "#ff80ab");
    host.style.setProperty("--accent",accent); host.style.setProperty("--primary",palette[0]||"#d6b3ff"); host.style.setProperty("--ink",inkFor(accent));
    setText(badge,ready?(untimed?"Only lyrics text":publication.timing==="word"?"Exact word by word sync":publication.timing==="line"?"Line by line sync":"Estimated word by word sync"):"Mac Beats");
    setText(sourceLabel,ready?publication.source+(publication.timing==="mixed"?` · ${publication.sourceWordCount} source-timed / ${publication.estimatedWordCount} estimated`:""):"");setText(footNote,untimed?"Lyrics text · no timing available":"Lyrics from your Mac · timing follows this tab");
    if(readingLabel){const shown=lyricTextMode==="romanized"&&mode==="macBeats",current=matching&&publication?.textMode===lyricTextMode,searching=current&&publication.readingStatus?.startsWith("Searching");readingLabel.hidden=!shown;setText(readingLabel,shown?(searching?"Finding a Latin reading…":current&&publication.readingOrigin==="local"?"Locally converted":current&&publication.readingOrigin==="source"?"Supplied reading":current&&publication.readingOrigin==="original"?"Original text":"Finding a Latin reading…"):"");readingLabel.title=current?(publication?.readingStatus||""):"";}
    badge.title=(publication?.source||"Local Mac app")+(ready&&publication.timing==="word"?" · Exact means supplied word timestamps; sung-word accuracy has not been measured.":"");
    setText(message, modeError || (!fresh ? "Open Mac Beats on your Mac to connect synced lyrics. Default lyrics remain available below."
      : !matching ? (playback?.isAdvertisement ? "Lyrics pause during ads." : "Waiting for the current track’s timeline…")
      : publication.status === "loading" ? "Finding lyrics for this recording…"
      : !ready ? (publication.message || "Synced lyrics are unavailable for this recording. Default lyrics remain below.") : ""));
    const simpleSymbols = visualStyle === "Simple" && !untimed && host.getAttribute("data-rest-kind") === "symbols";
    scroller.hidden = !sceneReady || (simpleSymbols&&!restHandoff?.simpleOutgoing) || (visualStyle !== "Simple"&&!untimed);
    if(stage) stage.hidden = !sceneReady || (visualStyle === "Simple"&&!simpleSymbols&&!restHandoff?.outgoing) || untimed;
    if (sceneReady) renderLines(publication);
    const visible = document.visibilityState !== "hidden" && (!host.getClientRects || host.getClientRects().length > 0);
    host.setAttribute("data-visible",String(visible));
    const media=document.querySelector("ytmusic-player video")||document.querySelector("video, audio");
    host.setAttribute("data-playing",String(mode==="macBeats"&&sceneReady&&visible&&!media?.paused&&!playback?.paused&&!playback?.buffering));
    if (mode === "macBeats" && sceneReady && !untimed && visible && !frame) frame = requestAnimationFrame(tick);
    if ((mode === "default" || !sceneReady || untimed || !visible) && frame) { cancelAnimationFrame(frame); frame = 0; }
  }

  function tick() {
    frame = 0;
    if (!host?.isConnected || !container?.matches(selector)) { discover(); return; }
    updateState();
    if (mode !== "macBeats" || !protocol.matchesTrack(publication, playback) || publication.timing==="untimed") return;
    const media = document.querySelector("ytmusic-player video") || document.querySelector("#movie_player video") || document.querySelector("video, audio");
    const player = document.querySelector("#movie_player");
    if (!media || !Number.isFinite(media.currentTime) || document.visibilityState === "hidden" || player?.classList.contains("ad-showing") || player?.classList.contains("ad-interrupting")) {
      cancelAnimationFrame(frame); frame = 0; return;
    }
    const position = media.currentTime + publication.timingOffset;
    const presentation=publication.status === "ready" && publication.timing !== "none"
      ? protocol.timedPresentation(flatWords,position) : {kind:"symbols",index:-1,lineID:-1};
    // Hold the actual cue endpoint in its original active layout. Neither
    // its word progress nor lyric geometry advances through the gap; expiry
    // still follows corrected song position, including pauses and seeks.
    const scenePosition=presentation.kind === "hold" ? flatWords[presentation.index].end : position;
    const lineIndex=presentation.kind !== "symbols" ? presentation.lineID : -1;
    const wordIndex=lineIndex < 0 ? -1 : flatWords[presentation.index].wordIndex;
    renderStage(scenePosition,lineIndex,wordIndex,media,presentation);
    const retainsSimpleLine=restHandoff?.simpleOutgoing===true;
    if (!retainsSimpleLine && lineIndex !== activeLine) {
      if (activeLine >= 0) {
        lineNodes[activeLine]?.classList.remove("active");
        for(const node of wordNodes[activeLine]||[]){node.classList.remove("done");node.style.setProperty("--progress","0%");}
      }
      for (let i = 0; i < lineNodes.length; i++) lineNodes[i].classList.toggle("past", lineIndex >= 0 && i < lineIndex);
      activeLine = lineIndex; activeWord = -2;
      if (lineIndex >= 0) {
        const node = lineNodes[lineIndex]; node.classList.add("active");
        if (visualStyle === "Simple" && performance.now() - userScrolledAt > 3000) {
          const top = node.offsetTop - scroller.offsetTop - scroller.clientHeight * .32;
          scroller.scrollTo({top: Math.max(0, top), behavior: reducedMotion.matches ? "instant" : "smooth"});
        }
      }
    }
    if (lineIndex >= 0) {
      if(visualStyle==="Simple")lineNodes[lineIndex].classList.toggle("handoff-immediate",restHandoff?.returning===true&&restHandoff.firstPaint);
      if (activeWord !== wordIndex) {
        for (let i = 0; i < wordNodes[lineIndex].length; i++) {
          const done = publication.lines[lineIndex].words[i].end <= scenePosition;
          const node = wordNodes[lineIndex][i]; node.classList.toggle("done", done);
          node.style.setProperty("--progress", done ? "100%" : "0%");
        }
        activeWord = wordIndex;
      }
      if (wordIndex >= 0) {
        const word = publication.lines[lineIndex].words[wordIndex];
        const progress = word.end > word.start ? Math.min(1, Math.max(0, (scenePosition - word.start) / (word.end - word.start))) : 1;
        wordNodes[lineIndex][wordIndex].style.setProperty("--progress", `${progress * 100}%`);
      }
    }
    if(restHandoff)restHandoff.firstPaint=false;
    if (media.paused || playback?.paused || playback?.buffering) { cancelAnimationFrame(frame); frame = 0; }
  }

  function discover() {
    discoveryPending = false;
    const target = document.querySelector(selector);
    if (!target) { if (container) unmount(); return; }
    mount(target);
  }

  function applyPublication(value) {
    const valid = protocol.validatePublication(value);
    if (!valid || (publication && valid.createdAt < publication.createdAt)) return false;
    publication = valid;
    // A publication is authoritative after an optimistic browser click has
    // either been acknowledged or expired. Updating it never writes preference.
    if (!pendingMode || pendingMode.expires < Date.now() / 1000 || valid.mode === pendingMode.mode) {
      pendingMode = null; mode = valid.mode;
    }
    updateState();
    return true;
  }

  globalThis.macBeatsLyricsPanel = Object.freeze({
    updatePlayback(value) { playback = value; updateState(); },
    updatePublication: applyPublication
  });
  const observer = new MutationObserver(records => {
    if (discoveryPending || !records.some(record => record.type === "attributes" || [...record.addedNodes, ...record.removedNodes].some(node => node.nodeType === 1 && node !== host))) return;
    discoveryPending = true; setTimeout(discover, 80);
  });
  observer.observe(document, {childList: true, subtree: true, attributes: true, attributeFilter: ["page-type"]});
  document.addEventListener?.("visibilitychange", () => { if(document.visibilityState==="hidden"){finishRestHandoff();lastPresentationKind="";lastPresentationSample=null;}measurePanel(); updateState(); });
  reducedMotion.addEventListener?.("change",()=>{finishRestHandoff();lastPresentationKind="";lastPresentationSample=null;updateState();});
  globalThis.addEventListener?.("resize",scheduleLayout);
  setInterval(() => { discover(); measurePanel(); updateState(); if (host?.isConnected) requestStatus(); }, 1000);
  discover();
})();
