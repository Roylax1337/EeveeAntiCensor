'use strict';
// Keep real content available without JavaScript. Open a linked settings item automatically.
function revealAnchor(){const hash=location.hash.slice(1);if(!hash)return;let target;try{target=document.getElementById(decodeURIComponent(hash))}catch{return}if(target instanceof HTMLDetailsElement){target.open=true;target.scrollIntoView({block:'start'});}}
window.addEventListener('hashchange',revealAnchor);revealAnchor();
for(const img of document.querySelectorAll('.shot img')){const fail=()=>img.closest('.shot').classList.add('missing');img.addEventListener('error',fail);if(img.complete&&!img.naturalWidth)fail();}

/* Yandex Metrika — EeveeAntiCensor */
(() => {
    const id = 115314859;
    const key = 'eac_analytics_consent';

    const read = () => {
        try {
            return localStorage.getItem(key);
        } catch {
            return null;
        }
    };

    function startAnalytics() {
        if (window.eacAnalyticsStarted) return;
        window.eacAnalyticsStarted = true;

        window.ym = window.ym || function () {
            (window.ym.a = window.ym.a || []).push(arguments);
        };
        window.ym.l = Date.now();

        const script = document.createElement('script');
        script.async = true;
        script.src = 'https://mc.yandex.ru/metrika/tag.js?id=' + id;
        document.head.appendChild(script);

        ym(id, 'init', {
            ssr: true,
            clickmap: false,
            trackLinks: true,
            accurateTrackBounce: true,
            webvisor: false
        });
    }

    function showConsent() {
        if (document.getElementById('eac-consent')) return;

        const panel = document.createElement('section');
        panel.id = 'eac-consent';
        panel.style.cssText =
            'background:#1c1c1c;color:#fff;padding:18px;' +
            'border-radius:16px;margin:12px 0 24px';

        panel.innerHTML = `
            <strong>Аналитика сайта</strong>
            <p style="color:#b3b3b3;font-size:14px">
                Разрешить Яндекс Метрике собирать статистику
                посещений и переходов по ссылкам?
                <a href="https://yandex.ru/legal/confidential/"
                   style="color:#1ed760">Конфиденциальность</a>
            </p>
        `;

        for (const [label, value] of [
            ['Разрешить', 'yes'],
            ['Отклонить', 'no']
        ]) {
            const button = document.createElement('button');
            button.textContent = label;
            button.style.cssText =
                'background:#303030;color:white;border:0;' +
                'border-radius:30px;padding:12px 18px;' +
                'margin:4px;cursor:pointer;font:inherit';

            button.onclick = () => {
                try {
                    localStorage.setItem(key, value);
                } catch {}

                panel.remove();

                if (value === 'yes') {
                    startAnalytics();
                } else if (window.eacAnalyticsStarted) {
                    location.reload();
                }
            };
            panel.appendChild(button);
        }

        (document.querySelector('main') ||
            document.body).prepend(panel);
    }

    const consent = read();

    if (consent === 'yes') startAnalytics();
    if (!consent) showConsent();

    const settings = document.createElement('button');
    settings.textContent = 'Настройки аналитики';
    settings.style.cssText =
        'background:none;color:#b3b3b3;border:0;' +
        'padding:12px;cursor:pointer;font:inherit';

    settings.onclick = () => {
        showConsent();
        document.getElementById('eac-consent')
            ?.scrollIntoView({behavior: 'smooth'});
    };

    (document.querySelector('footer') ||
        document.querySelector('main') ||
        document.body).appendChild(settings);
})();
