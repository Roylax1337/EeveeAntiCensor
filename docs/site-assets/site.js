'use strict';
// Keep real content available without JavaScript. Open a linked settings item automatically.
function revealAnchor(){const hash=location.hash.slice(1);if(!hash)return;let target;try{target=document.getElementById(decodeURIComponent(hash))}catch{return}if(target instanceof HTMLDetailsElement){target.open=true;target.scrollIntoView({block:'start'});}}
window.addEventListener('hashchange',revealAnchor);revealAnchor();
for(const img of document.querySelectorAll('.shot img')){const fail=()=>img.closest('.shot').classList.add('missing');img.addEventListener('error',fail);if(img.complete&&!img.naturalWidth)fail();}

/* Yandex Metrika */
(function(m,e,t,r,i,k,a){
    m[i]=m[i]||function(){
        (m[i].a=m[i].a||[]).push(arguments)
    };
    m[i].l=1*new Date();
    for(var j=0;j<document.scripts.length;j++){
        if(document.scripts[j].src===r){return;}
    }
    k=e.createElement(t);
    a=e.getElementsByTagName(t)[0];
    k.async=1;
    k.src=r;
    a.parentNode.insertBefore(k,a);
})(window,document,'script',
'https://mc.yandex.ru/metrika/tag.js?id=115314859','ym');

ym(115314859,'init',{
    ssr:true,
    clickmap:true,
    accurateTrackBounce:true,
    trackLinks:true,
    webvisor:false
});
