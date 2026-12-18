/* Shared validation for the service worker and isolated Lyrics-tab renderer. */
(() => {
  "use strict";
  const finite = value => typeof value === "number" && Number.isFinite(value);
  const text = (value, limit) => typeof value === "string" && value.length <= limit;
  const styles = Object.freeze(["Simple", "Ship", "Fisheye Visual", "Visual", "Constellation", "Spotlight", "Ribbon", "Divide Ink", "Sharks", "Michael Jackson", "Sunflower", "Spider-Verse", "Punk Rocker", "Haikyuu", "Blue Lock", "Naruto", "Fullmetal Alchemist"]);
  const style = value => styles.includes(value);
  const legacyStyles = new Map([["JJK","Visual"], ["Cutout", "Sunflower"], ["Neon Sign", "Spider-Verse"], ["Cinema", "Sharks"], ["Fisheye","Visual"], ["Orbit","Constellation"], ["Cascade","Ribbon"], ["Ripple","Ribbon"], ["Waveform","Michael Jackson"], ["Stacked Type","Punk Rocker"], ["After Hours","Naruto"]]);
  const canonicalStyle = value => legacyStyles.get(value) || (style(value) ? value : null);
  const mode = value => value === "default" || value === "macBeats";
  const textMode = value => value === "original" || value === "romanized";
  function validatePublication(value, now = Date.now() / 1000) {
    if (!value || value.protocolVersion !== 1 || !mode(value.mode)
        || !text(value.revision, 128) || !value.revision
        || !finite(value.createdAt) || !finite(value.expiresAt)
        || value.createdAt > now + 1 || value.expiresAt <= now || value.expiresAt <= value.createdAt
        || value.expiresAt - value.createdAt > 12 || now - value.createdAt > 12
        || !(value.mediaId === null || text(value.mediaId, 256))
        || !["ready", "loading", "unavailable", "waiting"].includes(value.status)
        || !["word", "mixed", "line", "estimated", "untimed", "none"].includes(value.timing)
        || (value.designIteration!==undefined && (!Number.isInteger(value.designIteration)||value.designIteration<1||value.designIteration>5))
        || (value.styleRefinement!==undefined && (!Number.isInteger(value.styleRefinement)||value.styleRefinement<1||value.styleRefinement>10))
        || (value.sceneRefinement!==undefined && (!Number.isInteger(value.sceneRefinement)||value.sceneRefinement<1||value.sceneRefinement>10))
        || (value.wordArtRefinement!==undefined && (!Number.isInteger(value.wordArtRefinement)||value.wordArtRefinement<1||value.wordArtRefinement>10))
        || (value.compositionIteration!==undefined && (!Number.isInteger(value.compositionIteration)||value.compositionIteration<1||value.compositionIteration>3))
        || (value.textMode !== undefined && !textMode(value.textMode))
        || (value.readingOrigin !== undefined && !["original", "source", "local"].includes(value.readingOrigin))
        || (value.readingStatus !== undefined && !text(value.readingStatus, 512))
        || !finite(value.timingOffset) || Math.abs(value.timingOffset) > 600
        || !text(value.title, 512) || !text(value.artist, 512)
        || !text(value.message, 512) || !text(value.source, 256)
        || (value.style !== undefined && !canonicalStyle(value.style)) || (value.palette !== undefined && (!Array.isArray(value.palette) || value.palette.length > 3 || value.palette.some(color => typeof color !== "string" || !/^#[0-9a-f]{6}$/i.test(color)))) || !Array.isArray(value.lines) || value.lines.length > 1500) return null;
    let previous = -1;
    for (const line of value.lines) {
      if(value.timing==="untimed" && (line.start!==0||line.end!==0||line.words?.length!==0))return null;
      if (!text(line.text, 2000) || !finite(line.start) || !finite(line.end)
          || line.start < 0 || line.start < previous || line.end < line.start || line.end > 86400
          || !Array.isArray(line.words) || line.words.length > 160) return null;
      previous = line.start;
      let previousWord = -1;
      for (const word of line.words) {
        if (!text(word.text, 256) || !finite(word.start) || !finite(word.end)
            || word.start < 0 || word.start < previousWord || word.end < word.start || word.end > 86400
            || (word.timing !== undefined && !["sourceWord", "estimated"].includes(word.timing))) return null;
        previousWord = word.start;
        if(value.timing==="word"&&word.timing==="estimated")return null;
        if(["estimated","line"].includes(value.timing)&&word.timing==="sourceWord")return null;
      }
    }
    if(value.timing==="mixed"){
      const words=value.lines.flatMap(line=>line.words);
      if(!Number.isInteger(value.sourceWordCount)||!Number.isInteger(value.estimatedWordCount)
        ||value.sourceWordCount<=0||value.estimatedWordCount<=0
        ||words.filter(word=>word.timing==="sourceWord").length!==value.sourceWordCount
        ||words.filter(word=>word.timing==="estimated").length!==value.estimatedWordCount
        ||value.sourceWordCount+value.estimatedWordCount!==words.length)return null;
    }
    if (value.status === "ready" && !value.lines.length) return null;
    if (value.timing==="untimed" && !value.lines.some(line=>line.text.trim()))return null;
    return value.style !== undefined && canonicalStyle(value.style) !== value.style ? {...value, style: canonicalStyle(value.style)} : value;
  }
  function matchesTrack(publication, playback, now = Date.now() / 1000) {
    return !!publication && publication.expiresAt > now && !!publication.mediaId
      && !!playback?.connected && !playback.isAdvertisement && publication.mediaId === playback.mediaId;
  }
  // Finite text-bank handoffs mirror the native style signatures. Geometry
  // is normalized to the panel; no source timing or playback clock lives here.
  const handoffRecipes = Object.freeze([
    ["Simple","QuietUnderline",.42,[0,-.018,.985,1,0],"M20 62H80M35 68H65"],
    ["Ship","WakeRoll",.52,[-.06,.035,.92,.98,-4],"M18 50L38 40L56 50L38 60ZM24 68Q48 58 76 68M32 76Q52 68 70 76"],
    ["Fisheye Visual","LensPinch",.46,[0,0,.56,1.12,0],"M16 50Q50 12 84 50Q50 88 16 50ZM36 50A14 22 0 1 0 64 50A14 22 0 1 0 36 50"],
    ["Visual","PrismBurst",.48,[.025,-.02,1.07,.96,3],"M50 12L57 36L82 24L65 45L90 54L63 60L74 84L52 69L32 88L35 63L10 57L34 47L22 24L44 36Z"],
    ["Constellation","StarScatter",.58,[.02,.015,1.09,1.06,6],"M12 68L35 42L62 57L85 25M35 32V52M25 42H45M62 48V66M53 57H71M85 17V33M77 25H93"],
    ["Spotlight","BeamLift",.46,[0,-.08,.88,1.02,0],"M42 16H58L82 78H18ZM26 82H74M38 88H62"],
    ["Ribbon","SilkFold",.54,[.05,-.018,.85,.98,-5],"M10 62C30 20 68 80 90 38M10 70C32 28 68 88 90 46M25 68L17 79L34 75M73 34L83 22L68 27"],
    ["Divide Ink","BrushSweep",.56,[-.025,.015,1.07,.90,-2],"M12 59L78 34L88 42L20 69M17 75L75 52M24 80L61 65M28 32L35 45M43 23L46 35"],
    ["Sharks","FinWake",.52,[.08,.02,.90,.98,2],"M14 64Q38 57 48 22Q55 51 82 63M12 73Q32 63 50 73T88 73M20 82Q38 74 58 82"],
    ["Michael Jackson","MarqueeStep",.50,[-.025,-.025,.96,1.02,-3],"M50 15L57 37L82 37L62 52L69 78L50 63L30 78L38 53L18 37H43ZM12 85L30 80M71 84L89 77"],
    ["Sunflower","PetalTurn",.50,[.015,.025,.92,.96,-8],"M50 32C20 3 12 42 35 49C5 67 35 91 49 65C65 96 90 63 66 50C96 30 65 8 50 32ZM41 50A9 9 0 1 0 59 50A9 9 0 1 0 41 50"],
    ["Spider-Verse","WebRelease",.56,[-.05,-.035,.93,1,5],"M50 50L7 14M50 50L93 14M50 50L93 86M50 50L7 86M50 50V5M50 50V95M26 30Q50 38 74 30M26 70Q50 62 74 70M16 22Q50 6 84 22M16 78Q50 94 84 78"],
    ["Punk Rocker","HopeTear",.52,[0,-.015,1.03,.92,-4],"M15 28L32 20L46 25L63 17L85 27L78 61L51 85L23 63ZM31 40L63 32L72 44L40 51L67 58L43 68L31 59M7 38L18 43M82 71L94 78"],
    ["Haikyuu","SpikeArc",.50,[.015,.075,1.02,.78,4],"M18 23Q53 4 72 35L82 58M73 51L83 61L85 47M15 73H86M24 66V86M40 66V86M56 66V86M72 66V86M16 81H86"],
    ["Blue Lock","EgoKick",.46,[.085,-.015,.90,.90,8],"M53 30L64 36L61 50L47 53L39 42ZM53 30L50 19M64 36L78 31M61 50L69 65M47 53L38 69M39 42L25 40M16 69L34 58M9 79L29 68M78 75L88 64L96 75L87 87Z"],
    ["Naruto","SmokeSeal",.60,[-.035,-.025,1.06,.92,-7],"M22 62C0 36 34 13 50 34C68 7 97 41 75 54C99 76 56 96 49 70C24 94 9 72 22 62ZM36 53C29 36 59 30 64 49C71 68 39 75 38 57M60 24L74 12L78 24L68 37Z"],
    ["Fullmetal Alchemist","AlchemyGate",.60,[0,0,.72,.72,12],"M15 50A35 35 0 1 0 85 50A35 35 0 1 0 15 50M23 50A27 27 0 1 0 77 50A27 27 0 1 0 23 50M50 20L76 65H24ZM50 80L24 35H76ZM50 8V20M8 50H20M80 50H92M50 80V92"]
  ].map(([style,name,duration,motion,path])=>Object.freeze({style,name,duration,motion:Object.freeze(motion),path})));
  const handoffRecipe = value => handoffRecipes.find(recipe=>recipe.style===value) || handoffRecipes[0];
  function handoffPose(recipe, fraction, width, height, returning=false) {
    const clamp=value=>Math.min(1,Math.max(0,value)),smooth=value=>{const t=clamp(value);return t*t*t*(t*(t*6-15)+10);};
    const p=finite(fraction)?clamp(fraction):0,e=smooth(p),arc=Math.sin(Math.PI*e),sway=Math.sin(2*Math.PI*e);
    const w=finite(width)?Math.min(65536,Math.max(1,width)):1,h=finite(height)?Math.min(65536,Math.max(1,height)):1;
    const [dx,dy,sx,sy,angle]=recipe.motion;
    let x=dx*w*e,y=dy*h*e,scaleX=1+(sx-1)*e,scaleY=1+(sy-1)*e,rotation=angle*e,skew=0,clipPath="none";
    switch(recipe.name){
      case "WakeRoll":y+=h*.018*arc;rotation=angle*arc;break;
      case "LensPinch":scaleX=1-.44*Math.sin(p*Math.PI/2);scaleY=1+.12*e;break;
      case "PrismBurst":scaleX=1+.11*arc+.04*e;scaleY=1+.06*arc-.04*e;rotation=angle*arc;break;
      case "StarScatter":y+=h*.012*sway;scaleX=1+.09*e;scaleY=1+.09*e;break;
      case "BeamLift":clipPath=p?`ellipse(${100-80*e}% ${100-90*e}% at 50% 50%)`:"none";break;
      case "SilkFold":skew=-8*arc;rotation=angle*e;break;
      case "BrushSweep":{const edge=110-130*e;clipPath=p?`polygon(0 0,${edge}% 0,${edge-7}% 18%,${edge+3}% 35%,${edge-5}% 55%,${edge+5}% 74%,${edge-4}% 100%,0 100%)`:"none";break;}
      case "FinWake":x=dx*w*e*e;y-=h*.018*arc;skew=5*arc;break;
      case "MarqueeStep":x+=w*.026*sway*(1-e);y-=h*.025*sway*sway;rotation=angle*sway;break;
      case "PetalTurn":rotation=angle*e-12*arc;scaleX-=.04*arc;scaleY+=.035*arc;break;
      case "WebRelease":{const spring=Math.sin(2.8*Math.PI*p)*Math.sin(Math.PI*p)*Math.exp(-2*p);x+=w*.025*spring;y+=h*.015*arc;rotation+=3*spring;break;}
      case "HopeTear":{const edge=110-130*e;clipPath=p?`polygon(0 0,100% 0,100% ${edge-9}%,82% ${edge+3}%,63% ${edge-7}%,44% ${edge+5}%,24% ${edge-4}%,0 ${edge}%)`:"none";rotation-=2*arc;break;}
      case "SpikeArc":x=dx*w*arc;y=dy*h*e+h*.025*arc;scaleX+=.06*arc;scaleY-=.08*arc;rotation=angle*arc;break;
      case "EgoKick":{const kick=smooth((p-.20)/.80),wind=p<.30?Math.sin(Math.PI*p/.30)**2:0;x=dx*w*kick-w*.015*wind;y=dy*h*kick-h*.018*Math.sin(Math.PI*kick);rotation=angle*kick-3*wind;scaleX=1-.10*kick+.03*wind;scaleY=1-.10*kick;break;}
      case "SmokeSeal":x+=w*.015*Math.sin(3*Math.PI*e)*arc;y+=h*.015*Math.cos(3*Math.PI*e)*arc;scaleX=scaleY=1-.28*e;rotation=-7*e-16*e*e;break;
      case "AlchemyGate":rotation=angle*e+18*arc;clipPath=p?`circle(${100-75*e}% at 50% 50%)`:"none";break;
    }
    if(returning){x*=.65;y*=.65;rotation*=-.65;skew*=.65;}
    return {x,y,scaleX,scaleY,rotation,skew,clipPath,opacity:1-e};
  }
  const lyricRestHoldDuration = 2;
  function activeIndex(items, position) {
    if (!finite(position)) return -1;
    let low = 0, high = items.length;
    while (low < high) {
      const middle = (low + high) >>> 1;
      if (items[middle].start <= position) low = middle + 1;
      else high = middle;
    }
    const index = low - 1;
    return index >= 0 && position < items[index].end ? index : -1;
  }
  // Visual holding never changes the source cue or adds a source timestamp.
  // Provider order is retained for overlapping/interleaved cue sequences.
  function timedPresentation(cues, position) {
    if (!finite(position)) return {kind:"symbols", index:-1, lineID:-1};
    const index = cues.findLastIndex(cue => finite(cue.start) && cue.start <= position && typeof cue.text === "string" && cue.text.trim());
    const cue = cues[index];
    if (!cue || !finite(cue.start) || !finite(cue.end) || cue.end <= cue.start || position < cue.start)
      return {kind:"symbols", index:-1, lineID:-1};
    const lineID = Number.isInteger(cue.lineID) ? cue.lineID : index;
    if (position < cue.end) return {kind:"active", index, lineID};
    return {kind:position - cue.end < lyricRestHoldDuration ? "hold" : "symbols", index, lineID};
  }
  // A deliberately small, deterministic visual vocabulary. This associates
  // familiar words with original drawings; it does not claim language analysis.
  const wordArtVocabulary = Object.freeze([
    ["heart", /\b(love|loving|heart|kiss|darling|baby|soul)\b|愛|恋|好き|दिल|प्यार/iu],
    ["home", /\b(home|house|castle|town|family|room|door)\b|家|城|故郷|घर/iu],
    ["road", /\b(road|way|street|run|running|walk|journey|mile|miles|drive|car)\b|道|走|旅|रास्ता/iu],
    ["sky", /\b(sky|star|stars|moon|night|cloud|sun|sunrise|morning)\b|空|星|月|夜|आसमान/iu],
    ["fire", /\b(fire|burn|burning|light|bright|spark|flame|shine|glow)\b|火|炎|光|आग/iu],
    ["music", /\b(dance|dancing|song|sing|music|beat|sound|voice|rhythm)\b|踊|歌|音|नाच|गीत/iu],
    ["time", /\b(time|clock|yesterday|tomorrow|remember|memory|young|old|forever)\b|時|明日|昨日|思い出|याद/iu],
    ["water", /\b(water|rain|river|ocean|sea|wave|waves|tears|cry)\b|水|雨|海|涙|बारिश/iu],
    ["flight", /\b(fly|flying|wing|wings|free|freedom|wind|away|high)\b|飛|翼|風|उड़/iu],
    ["flower", /\b(flower|sunflower|bloom|grow|garden|spring|leaf|leaves)\b|花|春|葉|फूल/iu]
  ]);
  const lexicalArtCache=new Map();
  function lexicalArtCategory(word) {
    const key=String(word).normalize("NFKC").toLocaleLowerCase();
    if(lexicalArtCache.has(key))return lexicalArtCache.get(key);
    const result=wordArtVocabulary.find(([,pattern])=>pattern.test(key))?.[0]||null;
    if(lexicalArtCache.size>=512)lexicalArtCache.clear();lexicalArtCache.set(key,result);return result;
  }
  function wordArtCategory(word, line = "", index = 0) {
    const direct = lexicalArtCategory(word);
    if (direct) return direct;
    const tokens = String(line).normalize("NFKC").split(/\s+/u);
    const ranked = tokens.map((text, position) => ({text, distance:Math.abs(position-index)})).sort((a,b) => a.distance-b.distance);
    for (const token of ranked) { const match=lexicalArtCategory(token.text);if(match)return match; }
    return "abstract";
  }
  globalThis.MacBeatsLyricsProtocol = Object.freeze({mode, textMode, styles, style, canonicalStyle, validatePublication, matchesTrack, activeIndex, timedPresentation, lyricRestHoldDuration, handoffRecipes, handoffRecipe, handoffPose, wordArtCategory});
})();
