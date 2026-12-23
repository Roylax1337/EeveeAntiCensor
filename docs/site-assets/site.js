'use strict';
// Keep real content available without JavaScript. Open a linked settings item automatically.
function revealAnchor(){const hash=location.hash.slice(1);if(!hash)return;let target;try{target=document.getElementById(decodeURIComponent(hash))}catch{return}if(target instanceof HTMLDetailsElement){target.open=true;target.scrollIntoView({block:'start'});}}
window.addEventListener('hashchange',revealAnchor);revealAnchor();
for(const img of document.querySelectorAll('.shot img')){const fail=()=>img.closest('.shot').classList.add('missing');img.addEventListener('error',fail);if(img.complete&&!img.naturalWidth)fail();}
