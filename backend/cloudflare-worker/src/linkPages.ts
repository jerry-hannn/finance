import type { PlaidLinkSessionRow } from "./types.ts";

function safeJsonForScript(obj: unknown): string {
  return JSON.stringify(obj).replace(/</g, "\\u003c").replace(/>/g, "\\u003e");
}

/**
 * Matte-dark hosted Plaid Link HTML page opened inside Apple's ASWebAuthenticationSession.
 * Handles both initial launch (/plaid/link) and OAuth redirect resume (/plaid/oauth-redirect)
 * for Chase, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA —
 * requiring zero Associated Domains or paid Apple Developer capabilities.
 */
export function renderPlaidLinkHtml(
  session: PlaidLinkSessionRow,
  isOAuthResume: boolean
): string {
  const bootstrap = safeJsonForScript({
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
      cursor: pointer;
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
    <div class="brand">duet</div>
    <div class="status" id="status">${
      isOAuthResume ? "Finishing secure bank sign-in..." : "Opening Plaid Link..."
    }</div>
    <button class="btn" id="retryBtn" type="button">Return to Duet</button>
  </div>

  <script>
    (function () {
      const cfg = ${bootstrap};
      const statusEl = document.getElementById("status");
      const spinnerEl = document.getElementById("spinner");
      const retryBtn = document.getElementById("retryBtn");

      function finish(params) {
        const query = new URLSearchParams(params).toString();
        const deepLink = "duet://plaid-callback?" + query;
        spinnerEl.style.display = "none";
        statusEl.textContent = "Returning to Duet...";
        retryBtn.style.display = "block";
        retryBtn.onclick = function () { window.location.href = deepLink; };
        window.location.href = deepLink;
      }

      if (!window.Plaid) {
        finish({ status: "error", error: "Could not load Plaid Link script." });
        return;
      }

      const options = {
        token: cfg.linkToken,
        onSuccess: function (publicToken, metadata) {
          const inst = (metadata && metadata.institution) || {};
          finish({
            status: "success",
            public_token: publicToken || "",
            institution_id: inst.institution_id || "",
            institution_name: inst.name || "",
            partner_role: cfg.partnerRole,
            mode: cfg.mode,
            item_id: cfg.itemId || ""
          });
        },
        onExit: function (err) {
          finish({
            status: err ? "error" : "exit",
            error: err ? (err.display_message || err.error_message || err.error_code || "Link exited") : "",
            partner_role: cfg.partnerRole,
            mode: cfg.mode,
            item_id: cfg.itemId || ""
          });
        }
      };

      if (cfg.isOAuthResume) {
        options.receivedRedirectUri = window.location.href;
      }

      try {
        const handler = window.Plaid.create(options);
        handler.open();
      } catch (e) {
        finish({ status: "error", error: String(e && e.message ? e.message : e) });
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
