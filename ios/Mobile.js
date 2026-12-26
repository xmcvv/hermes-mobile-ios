// App-only layout fixes. Hermes owns its visualViewport and the chat scroll position.
(() => {
  const style = document.createElement('style');
  style.id = 'hm-mobile-layout';
  style.textContent = `
    @media (max-width: 768px) {
      input:not([type=range]):not([type=checkbox]):not([type=radio]),
      textarea:not([aria-hidden=true]), select, [data-slot=composer-rich-input] {
        font-size: 16px !important;
      }
      [data-slot=composer-rich-input] {
        max-height: clamp(48px, 23vh, 150px) !important;
        overflow-y: auto; overflow-wrap: anywhere; overscroll-behavior: contain;
      }
      footer[data-slot=statusbar] {
        height: 32px !important; overflow-x: auto !important; overflow-y: hidden;
        overscroll-behavior-x: contain; scrollbar-width: none;
      }
      footer[data-slot=statusbar]::-webkit-scrollbar { display: none; }
      footer[data-slot=statusbar] > div {
        flex: none !important; overflow: visible !important; width: max-content;
      }
      footer[data-slot=statusbar] button { min-width: 32px; white-space: nowrap; flex-shrink: 0; }
      [data-slot=dialog-content]:not([data-fullscreen]) {
        max-width: calc(100vw - 20px) !important; max-height: calc(100vh - 20px) !important;
        overflow-y: auto; overscroll-behavior: contain;
      }
      [data-slot=dropdown-menu-content], [data-slot=popover-content] {
        max-width: calc(100vw - 12px) !important; overflow-wrap: anywhere;
      }
    }
    @media (max-height: 410px) and (max-width: 768px) {
      [data-slot=composer-rich-input] { max-height: clamp(36px, 17vh, 68px) !important; }
      footer[data-slot=statusbar] { height: 24px !important; }
    }
  `;
  if (document.documentElement) document.documentElement.appendChild(style);
  else document.addEventListener('DOMContentLoaded', () => document.head.appendChild(style), {once:true});
})();
