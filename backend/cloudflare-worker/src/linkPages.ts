import type { PlaidLinkSessionRow } from "./types.ts";

function safeJsonForScript(obj: unknown): string {
  return JSON.stringify(obj).replace(/</g, "\\u003c").replace(/>/g, "\\u003e");
}

/**
 * Matte-dark hosted Plaid Link HTML page opened in Mobile Safari (or desktop browser).
 * Handles both initial launch (/plaid/link) and OAuth redirect resume (/plaid/oauth-redirect)
 * for Chase App-to-App, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA
 * without needing paid Apple Associated Domains / Universal Links.
 *
 * On completion, exchanges & syncs the Plaid Item directly via POST /plaid/complete on the Worker
 * before deep-linking back to Duet (`duet://plaid-callback?status=completed...`) so the connection
 * succeeds even if the user returns to Duet manually via the iOS App Switcher.
 */
export function renderPlaidLinkHtml(
  session: PlaidLinkSessionRow,
  isOAuthResume: boolean
): string {
  const bootstrap = safeJsonForScript({
    sessionId: session.session_id,
    linkToken: session.link_token,
    partnerRole: session.partner_role,
    mode: session.mode,
    itemId: session.item_id ?? "",
    isOAuthResume,
  });

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>Duet — Connect Account</title>
  <script src="https://cdn.plaid.com/link/v2/stable/link-initialize.js"></script>
  <style>
    :root { color-scheme: dark; }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100vh;
      background: #09090B;
      color: #FAFAFA;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 24px;
    }
    .card {
      width: 100%;
      max-width: 360px;
      background: #131316;
      border: 1px solid rgba(255,255,255,0.08);
      border-radius: 18px;
      padding: 28px 22px;
      text-align: center;
    }
    .brand {
      font-size: 22px;
      font-weight: 700;
      letter-spacing: -0.5px;
      margin-bottom: 10px;
    }
    .status {
      font-size: 14px;
      color: #A1A1AA;
      line-height: 1.5;
      margin-bottom: 20px;
    }
    .btn {
      display: none;
      width: 100%;
      padding: 13px 16px;
      border-radius: 12px;
      border: none;
      background: #FAFAFA;
      color: #09090B;
      font-weight: 600;
      font-size: 15px;
      text-decoration: none;
      cursor: pointer;
    }
    .check {
      display: none;
      width: 34px;
      height: 34px;
      border-radius: 50%;
      background: rgba(52,211,153,0.16);
      color: #34D399;
      font-size: 18px;
      line-height: 34px;
      margin: 0 auto 14px;
      font-weight: 700;
    }
    .spinner {
      width: 24px;
      height: 24px;
      border: 2.5px solid rgba(255,255,255,0.14);
      border-top-color: #FAFAFA;
      border-radius: 50%;
      margin: 0 auto 14px;
      animation: spin 0.8s linear infinite;
    }
    @keyframes spin { to { transform: rotate(360deg); } }
  </style>
</head>
<body>
  <div class="card">
    <div class="spinner" id="spinner"></div>
    <div class="check" id="check">&#10003;</div>
    <div class="brand">duet</div>
    <div class="status" id="status">${
      isOAuthResume ? "Finishing secure bank sign-in..." : "Opening Plaid Link..."
    }</div>
    <a class="btn" id="returnBtn" href="#">Return to Duet</a>
  </div>

  <script>
    (function () {
      const cfg = ${bootstrap};
      const statusEl = document.getElementById("status");
      const spinnerEl = document.getElementById("spinner");
      const checkEl = document.getElementById("check");
      const returnBtn = document.getElementById("returnBtn");

      try {
        if (cfg.sessionId) {
          window.localStorage.setItem("duet_plaid_session", cfg.sessionId);
        }
      } catch (_) {}

      function clearStoredSession() {
        try { window.localStorage.removeItem("duet_plaid_session"); } catch (_) {}
      }

      function showReturn(deepLink, message, isSuccess) {
        spinnerEl.style.display = "none";
        if (isSuccess) {
          checkEl.style.display = "block";
        }
        statusEl.textContent = message;
        returnBtn.href = deepLink;
        returnBtn.style.display = "block";
        setTimeout(function () {
          window.location.href = deepLink;
        }, 250);
      }

      function finishWithDeepLink(params, message, isSuccess) {
        const query = new URLSearchParams(params).toString();
        const deepLink = "duet://plaid-callback?" + query;
        showReturn(deepLink, message || "Returning to Duet...", Boolean(isSuccess));
      }

      if (!window.Plaid) {
        finishWithDeepLink({ status: "error", error: "Could not load Plaid Link script." }, "Could not load Plaid Link.", false);
        return;
      }

      const options = {
        token: cfg.linkToken,
        onSuccess: async function (publicToken, metadata) {
          const inst = (metadata && metadata.institution) || {};
          const instId = inst.institution_id || "";
          const instName = inst.name || "Connected Bank";

          spinnerEl.style.display = "block";
          checkEl.style.display = "none";
          returnBtn.style.display = "none";
          statusEl.textContent = "Saving " + instName + " and syncing accounts...";

          try {
            const resp = await fetch("/plaid/complete", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({
                sessionId: cfg.sessionId,
                publicToken: publicToken || "",
                institutionId: instId,
                institutionName: instName
              })
            });
            const data = await resp.json().catch(function () { return {}; });
            if (resp.ok && data.ok) {
              clearStoredSession();
              const finalName = data.institutionName || instName;
              finishWithDeepLink(
                {
                  status: "completed",
                  institution_name: finalName,
                  partner_role: cfg.partnerRole,
                  mode: data.mode || cfg.mode,
                  item_id: data.itemId || cfg.itemId || ""
                },
                finalName + " is connected! Tap below if Duet does not open automatically.",
                true
              );
              return;
            }

            if (resp.status >= 400 && resp.status < 500) {
              clearStoredSession();
              const errMsg = data.error || "Could not complete bank connection.";
              finishWithDeepLink(
                { status: "error", error: errMsg },
                errMsg,
                false
              );
              return;
            }
          } catch (_) {
            // Network hiccup while posting to Worker: fall back to handing token directly to Duet app
          }

          finishWithDeepLink(
            {
              status: "success",
              public_token: publicToken || "",
              institution_id: instId,
              institution_name: instName,
              partner_role: cfg.partnerRole,
              mode: cfg.mode,
              item_id: cfg.itemId || ""
            },
            "Tap below to finish connecting " + instName + " in Duet.",
            true
          );
        },
        onExit: function (err) {
          clearStoredSession();
          const errMsg = err ? (err.display_message || err.error_message || err.error_code || "Link exited") : "";
          finishWithDeepLink(
            {
              status: err ? "error" : "exit",
              error: errMsg,
              partner_role: cfg.partnerRole,
              mode: cfg.mode,
              item_id: cfg.itemId || ""
            },
            err ? errMsg : "Bank connection cancelled. Return to Duet.",
            false
          );
        }
      };

      if (cfg.isOAuthResume) {
        options.receivedRedirectUri = window.location.href;
      }

      try {
        const handler = window.Plaid.create(options);
        handler.open();
      } catch (e) {
        finishWithDeepLink(
          { status: "error", error: String(e && e.message ? e.message : e) },
          "Could not start Plaid Link.",
          false
        );
      }
    })();
  </script>
</body>
</html>`;
}

/**
 * Fallback OAuth resume page when cookies were stripped across an App-to-App redirect.
 * Reads `duet_plaid_session` from localStorage and fetches session bootstrap JSON via fetch()
 * WITHOUT changing window.location.href (keeping Plaid's receivedRedirectUri untouched).
 */
export function renderPlaidOAuthRecoveryHtml(): string {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>Duet — Resuming Bank Sign-In</title>
  <script src="https://cdn.plaid.com/link/v2/stable/link-initialize.js"></script>
  <style>
    :root { color-scheme: dark; }
    * { box-sizing: border-box; }
    body { margin:0; min-height:100vh; background:#09090B; color:#FAFAFA; font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif; display:flex; align-items:center; justify-content:center; padding:24px; }
    .card { width:100%; max-width:360px; background:#131316; border:1px solid rgba(255,255,255,0.08); border-radius:18px; padding:28px 22px; text-align:center; }
    .brand { font-size:22px; font-weight:700; letter-spacing:-0.5px; margin-bottom:10px; }
    .status { font-size:14px; color:#A1A1AA; line-height:1.5; margin-bottom:20px; }
    .btn { display:none; width:100%; padding:13px 16px; border-radius:12px; border:none; background:#FAFAFA; color:#09090B; font-weight:600; font-size:15px; text-decoration:none; }
    .spinner { width:24px; height:24px; border:2.5px solid rgba(255,255,255,0.14); border-top-color:#FAFAFA; border-radius:50%; margin:0 auto 14px; animation:spin 0.8s linear infinite; }
    @keyframes spin { to { transform: rotate(360deg); } }
  </style>
</head>
<body>
  <div class="card">
    <div class="spinner" id="spinner"></div>
    <div class="brand">duet</div>
    <div class="status" id="status">Resuming bank sign-in...</div>
    <a class="btn" id="returnBtn" href="duet://plaid-callback?status=error&error=Missing+session">Return to Duet</a>
  </div>
  <script>
    (async function () {
      const statusEl = document.getElementById("status");
      const spinnerEl = document.getElementById("spinner");
      const returnBtn = document.getElementById("returnBtn");

      function fail(msg) {
        spinnerEl.style.display = "none";
        statusEl.textContent = msg;
        returnBtn.href = "duet://plaid-callback?status=error&error=" + encodeURIComponent(msg);
        returnBtn.style.display = "block";
      }

      let sid = "";
      try { sid = window.localStorage.getItem("duet_plaid_session") || ""; } catch (_) {}
      if (!sid) {
        fail("Your bank link session expired. Return to Duet and tap Connect Bank again.");
        return;
      }

      try {
        const res = await fetch("/plaid/session-bootstrap?session=" + encodeURIComponent(sid));
        const cfg = await res.json();
        if (!res.ok || !cfg.linkToken) {
          fail(cfg.error || "Session expired. Please start again from Duet.");
          return;
        }
        const handler = window.Plaid.create({
          token: cfg.linkToken,
          receivedRedirectUri: window.location.href,
          onSuccess: async function (publicToken, metadata) {
            const inst = (metadata && metadata.institution) || {};
            const instName = inst.name || "Connected Bank";
            statusEl.textContent = "Saving " + instName + " and syncing accounts...";
            const completeRes = await fetch("/plaid/complete", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({
                sessionId: cfg.sessionId,
                publicToken: publicToken || "",
                institutionId: inst.institution_id || "",
                institutionName: instName
              })
            });
            const data = await completeRes.json().catch(function () { return {}; });
            try { window.localStorage.removeItem("duet_plaid_session"); } catch (_) {}
            if (completeRes.ok && data.ok) {
              const deepLink = "duet://plaid-callback?" + new URLSearchParams({
                status: "completed",
                institution_name: data.institutionName || instName,
                partner_role: cfg.partnerRole || "partnerA",
                mode: data.mode || cfg.mode || "new",
                item_id: data.itemId || cfg.itemId || ""
              }).toString();
              spinnerEl.style.display = "none";
              statusEl.textContent = (data.institutionName || instName) + " is connected! Tap below to return to Duet.";
              returnBtn.href = deepLink;
              returnBtn.style.display = "block";
              setTimeout(function () { window.location.href = deepLink; }, 250);
            } else {
              fail(data.error || "Could not save bank connection.");
            }
          },
          onExit: function (err) {
            try { window.localStorage.removeItem("duet_plaid_session"); } catch (_) {}
            const msg = err ? (err.display_message || err.error_message || "Link exited") : "Cancelled";
            fail(msg);
          }
        });
        handler.open();
      } catch (e) {
        fail("Could not resume bank sign-in. Please return to Duet and try again.");
      }
    })();
  </script>
</body>
</html>`;
}

export function renderPlaidErrorHtml(message: string): string {
  const safeMsg = message
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
  const backLink = `duet://plaid-callback?status=error&error=${encodeURIComponent(message)}`;
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Duet — Link Error</title>
  <style>
    body { margin:0; min-height:100vh; background:#09090B; color:#FAFAFA; font-family:-apple-system,sans-serif; display:flex; align-items:center; justify-content:center; padding:24px; }
    .card { max-width:360px; width:100%; background:#131316; border:1px solid rgba(255,255,255,0.08); border-radius:18px; padding:26px; text-align:center; }
    p { color:#A1A1AA; font-size:14px; line-height:1.5; }
    a { display:block; margin-top:18px; padding:12px; border-radius:12px; background:#FAFAFA; color:#09090B; text-decoration:none; font-weight:600; font-size:14px; }
  </style>
</head>
<body>
  <div class="card">
    <h3>Session Expired</h3>
    <p>${safeMsg}</p>
    <a href="${backLink}">Return to Duet</a>
  </div>
</body>
</html>`;
}
