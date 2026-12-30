// Elm の画面を起こし、/api/search の流れ（1行に1つの JSON）を Elm に渡す。
//
// 届いた行は、画面の描き直し1回ごとにまとめて渡す（1行ごとに描き直さない）。
// 新しい検索を始めたら、前の検索の接続を切る（サーバは、切れたら検索をやめる）。
(function () {
  "use strict";

  var app = Elm.Main.init({
    node: document.getElementById("app"),
    // 幅は、中身がはみ出していても変わらない値（表示領域の幅）を渡す
    flags: {
      width: document.documentElement.clientWidth,
      height: window.innerHeight,
      cloudflare: document.documentElement.hasAttribute("data-cloudflare"),
    },
  });

  var current = null;

  function stop() {
    if (current) {
      current.abort();
      current = null;
    }
  }

  app.ports.searchCancel.subscribe(stop);

  app.ports.searchStart.subscribe(function (plan) {
    stop();
    var mine = new AbortController();
    current = mine;

    var pending = [];
    var scheduled = false;

    function flush() {
      scheduled = false;
      if (current !== mine || pending.length === 0) return;
      var batch = pending;
      pending = [];
      app.ports.searchEvents.send(batch);
    }

    function line(text) {
      if (text.trim() === "") return;
      try {
        pending.push(JSON.parse(text));
      } catch (e) {
        return;
      }
      if (!scheduled) {
        scheduled = true;
        // 裏のタブでは requestAnimationFrame が止まるので、時間でも流す
        var done = false;
        var once = function () {
          if (done) return;
          done = true;
          flush();
        };
        window.requestAnimationFrame(once);
        window.setTimeout(once, 250);
      }
    }

    function closed(problem) {
      if (current !== mine) return;
      flush();
      current = null;
      app.ports.searchClosed.send(problem);
    }

    fetch("/api/search", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(plan),
      signal: mine.signal,
    })
      .then(function (res) {
        if (!res.ok || !res.body) {
          return res.text().then(function (t) {
            throw new Error(t || "HTTP " + res.status);
          });
        }
        var reader = res.body.getReader();
        var decoder = new TextDecoder();
        var rest = "";
        function step() {
          return reader.read().then(function (r) {
            if (r.done) {
              line(rest + decoder.decode());
              return;
            }
            rest += decoder.decode(r.value, { stream: true });
            var parts = rest.split("\n");
            rest = parts.pop();
            parts.forEach(line);
            return step();
          });
        }
        return step();
      })
      .then(function () {
        closed(null);
      })
      .catch(function (e) {
        closed(String((e && e.message) || e));
      });
  });
})();
