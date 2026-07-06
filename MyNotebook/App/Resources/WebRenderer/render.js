// Render markdown + LaTeX offline, safely. Loaded as an external script so the page CSP can set
// script-src 'self' (NO 'unsafe-inline') — that is what actually blocks injected inline event
// handlers (<svg onload>, <img onerror>, etc.). Defense in depth: DOMPurify strips dangerous
// nodes/attributes from marked's output BEFORE it reaches innerHTML, so hostile markup in model
// output cannot introduce script or handlers even if the CSP were relaxed.
marked.setOptions({ breaks: true, gfm: true });

function render(markdownText) {
  const el = document.getElementById('content');
  const dirty = marked.parse(markdownText);
  // Sanitize: allow standard formatting + tables; forbid scripts, event handlers, and risky URIs.
  const clean = DOMPurify.sanitize(dirty, {
    FORBID_TAGS: ['script', 'style', 'iframe', 'object', 'embed', 'form'],
    FORBID_ATTR: ['style', 'srcdoc'],
    ALLOW_DATA_ATTR: false
  });
  el.innerHTML = clean;
  // KaTeX auto-render operates on text nodes only (no innerHTML of untrusted content).
  renderMathInElement(el, {
    delimiters: [
      { left: "$$", right: "$$", display: true },
      { left: "$", right: "$", display: false }
    ],
    throwOnError: false
  });
  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.sizeChanged) {
    window.webkit.messageHandlers.sizeChanged.postMessage(document.body.scrollHeight);
  }
}
