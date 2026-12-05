/*! readlog consent: asks once whether reading may be measured and keeps the
 *  answer in one cookie; on posts a yes starts r.js.
 *  es5; before a yes it sends nothing, and it stores nothing but the answer;
 *  every path wrapped so the page never breaks.
 */
(function () {
  "use strict";
  try {
    var script = document.currentScript;
    if (!script) return;

    var site = script.getAttribute("data-site");
    var endpoint = script.getAttribute("data-endpoint");
    // only posts carry data-reader
    var reader = script.getAttribute("data-reader");
    if (!site || !endpoint) return;
    // a framed copy of a page is not a page someone opened
    if (window.self !== window.top) return;

    var PRIVACY = "/privacy#reading-only-if-you-agree";
    // 180 days, then the bar asks again
    var KEEP = "; Max-Age=15552000; Path=/; Secure; SameSite=Lax";
    // gpc counts as no: no bar, no reading
    var gpc = navigator.globalPrivacyControl === true;

    function stored() {
      var m = /(?:^|;\s*)rl_consent=(yes|no)(?:;|$)/.exec(document.cookie);
      return m ? m[1] : null;
    }

    function choice() { return gpc ? "no" : stored(); }

    function style(el, css) {
      for (var k in css) el.style[k] = css[k];
      return el;
    }

    // a button that looks like a link, with a 24 x 24 px hit area
    function linkButton(text, onPress) {
      var b = style(document.createElement("button"), {
        font: "inherit", color: "inherit", background: "none", border: "0", margin: "0",
        padding: "0", minWidth: "24px", minHeight: "24px", textDecoration: "underline", cursor: "pointer"
      });
      b.type = "button";
      b.textContent = text;
      b.addEventListener("click", onPress);
      return b;
    }

    function fill(el, before, button) {
      while (el.firstChild) el.removeChild(el.firstChild);
      el.appendChild(document.createTextNode(before));
      if (button) el.appendChild(button);
    }

    // the status line under a post's title while r.js runs
    var status = null;
    var started = false;

    function startReading() {
      try {
        // one reader per page view
        if (!reader || started || window.__rlRead) return;
        started = true;
        var anchor = document.querySelector("header.tali-title-block");
        if (!anchor) {
          var h1 = document.querySelector("h1");
          anchor = h1 && h1.parentNode;
        }
        if (anchor && anchor.parentNode) {
          status = style(document.createElement("p"), { color: "var(--tali-muted, #6b6b6b)", fontSize: "inherit" });
          status.className = "rl-status";
          status.setAttribute("aria-live", "polite");
          fill(status, "Measuring how you read this page. ", linkButton("Stop", stop));
          anchor.parentNode.insertBefore(status, anchor.nextSibling);
        }
        var s = document.createElement("script");
        s.src = reader;
        s.setAttribute("data-site", site);
        s.setAttribute("data-endpoint", endpoint);
        document.body.appendChild(s);
      } catch (e) { /* never break the page */ }
    }

    function stopReading() {
      if (window.__rlRead) {
        window.__rlRead.stop();
      } else {
        // r.js has not run yet: the guard keeps it from starting
        window.__rlRead = { stop: function () {} };
      }
    }

    // stop withdraws the yes for this browser
    function stop() {
      try {
        document.cookie = "rl_consent=no" + KEEP;
        stopReading();
        if (status) fill(status, "Stopped. Nothing more is measured in this browser.", null);
        showChoice();
      } catch (e) { /* never break the page */ }
    }

    // the privacy page's control: the current answer and a way to change it
    function showChoice() {
      var el = document.getElementById("rl-choice");
      if (!el) return;
      var c = choice();
      if (gpc) fill(el, "Global Privacy Control is on in this browser, which counts as No.", null);
      else if (c === "yes") fill(el, "Your choice in this browser: Yes, reading is measured on posts. ", linkButton("Change", reset));
      else if (c === "no") fill(el, "Your choice in this browser: No, reading is not measured. ", linkButton("Change", reset));
      else fill(el, "You have not chosen yet.", null);
    }

    var bar = null;
    var padBefore = "";

    function fitPad() {
      if (bar) document.body.style.paddingBottom = bar.offsetHeight + "px";
    }

    function hideQuestion() {
      if (!bar) return;
      bar.parentNode.removeChild(bar);
      bar = null;
      document.body.style.paddingBottom = padBefore;
      window.removeEventListener("resize", fitPad);
    }

    function answer(value) {
      return function () {
        try {
          document.cookie = "rl_consent=" + value + KEEP;
          hideQuestion();
          showChoice();
          if (value === "yes") startReading();
        } catch (e) { /* never break the page */ }
      };
    }

    // a bar at the bottom of the viewport: it covers no title and blocks no
    // scrolling, and the page gains room at its end so nothing hides under it
    function ask() {
      if (bar || gpc) return;
      bar = style(document.createElement("div"), {
        position: "fixed", left: "0", right: "0", bottom: "0", zIndex: "2147483000",
        background: "var(--tali-bg, #fff)", color: "var(--tali-fg, #222)",
        borderTop: "1px solid var(--tali-border-strong, #8b887f)",
        fontSize: "1rem", lineHeight: "1.4", boxSizing: "border-box",
        padding: "0.75rem 1rem calc(0.75rem + env(safe-area-inset-bottom, 0px))"
      });
      bar.className = "rl-consent";
      bar.setAttribute("role", "region");
      bar.setAttribute("aria-label", "Reading measurement");
      var inner = style(document.createElement("div"), {
        maxWidth: "40rem", margin: "0 auto", display: "flex", flexWrap: "wrap",
        alignItems: "center", gap: "0.5rem 1rem"
      });
      var text = style(document.createElement("p"), { margin: "0", flex: "1 1 16rem" });
      text.appendChild(document.createTextNode(
        "Can I see how you read the posts here? It shows me which parts work. Nothing identifies you. "));
      var link = style(document.createElement("a"), { color: "inherit", textDecoration: "underline" });
      link.href = PRIVACY;
      link.textContent = "What is measured";
      text.appendChild(link);
      var buttons = style(document.createElement("div"), { display: "flex", gap: "0.5rem" });
      ["Yes", "No"].forEach(function (label) {
        // the two answers look alike: same size, colour and weight
        var b = style(document.createElement("button"), {
          font: "inherit", color: "inherit", background: "transparent",
          border: "1px solid var(--tali-border-strong, #8b887f)", borderRadius: "var(--tali-radius, 4px)",
          minWidth: "5.5rem", minHeight: "44px", padding: "0 1rem", margin: "0", cursor: "pointer"
        });
        b.type = "button";
        b.value = label.toLowerCase();
        b.textContent = label;
        b.addEventListener("click", answer(b.value));
        buttons.appendChild(b);
      });
      inner.appendChild(text);
      inner.appendChild(buttons);
      bar.appendChild(inner);
      // first in the document, so keyboard and screen reader users meet it first
      document.body.insertBefore(bar, document.body.firstChild);
      padBefore = document.body.style.paddingBottom;
      fitPad();
      window.addEventListener("resize", fitPad);
    }

    // clears the answer and asks again; withdrawing is as easy as agreeing
    function reset() {
      try {
        if (gpc) return;
        document.cookie = "rl_consent=" + KEEP.replace("15552000", "0");
        showChoice();
        ask();
      } catch (e) { /* never break the page */ }
    }

    window.__rlConsent = { get: choice, reset: reset };

    var c = choice();
    if (c === null) ask();
    else if (c === "yes") startReading();
    showChoice();
  } catch (e) { /* never break the page */ }
})();
