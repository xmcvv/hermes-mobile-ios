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
        line-height: 24px !important; max-height: 152px !important;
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
    @media (max-height: 600px) and (max-width: 768px) {
      [data-slot=composer-rich-input] { max-height: 104px !important; }
    }
    @media (max-height: 410px) and (max-width: 768px) {
      [data-slot=composer-rich-input] { max-height: 56px !important; }
      footer[data-slot=statusbar] { height: 24px !important; }
    }
  `;
  // Resizing can leave the insertion point below the new scrollport. Only move the
  // focused editor, never the thread, and leave normal selection/IME input alone.
  let frame;
  const keepCaret = () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => {
      const el = document.activeElement;
      const sel = window.getSelection();
      if (!el?.matches('[data-slot=composer-rich-input]') || !sel?.rangeCount ||
          !sel.isCollapsed || !el.contains(sel.focusNode)) return;
      const range = sel.getRangeAt(0).cloneRange();
      let rect = range.getBoundingClientRect();
      if (!rect.height && range.startContainer.nodeType === 3 && range.startOffset) {
        range.setStart(range.startContainer, range.startOffset - 1);
        rect = range.getBoundingClientRect();
      }
      if (!rect.height) return;
      const box = el.getBoundingClientRect();
      if (rect.bottom > box.bottom - 4) el.scrollTop += Math.ceil(rect.bottom - box.bottom + 6);
      else if (rect.top < box.top + 4) el.scrollTop -= Math.ceil(box.top - rect.top + 6);
    });
  };
  window.addEventListener('resize', keepCaret, {passive:true});
  window.visualViewport?.addEventListener('resize', keepCaret, {passive:true});
  if (document.documentElement) document.documentElement.appendChild(style);
  else document.addEventListener('DOMContentLoaded', () => document.head.appendChild(style), {once:true});
})();
