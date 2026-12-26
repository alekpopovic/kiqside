defmodule Kiqside.Web.Admin do
  use Phoenix.Component
  import Kiqside.Web.I18n, only: [t: 2]

  def render(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <section>
      <h2>{t(@locale, "Managed users")}</h2>
      <p>
        {t(
          @locale,
          "Use an existing managed name to reset a password or change its role. Environment accounts are managed separately."
        )}
      </p>
      <form
        id="user-form"
        phx-submit="account"
        data-confirm={t(@locale, "Save this user and revoke their previous sessions?")}
      >
        <input type="hidden" name="action" value="user" />
        <input
          name="name"
          aria-label={t(@locale, "Account name")}
          placeholder={t(@locale, "Account name")}
          required
          maxlength="64"
        />
        <input
          type="password"
          name="password"
          autocomplete="new-password"
          aria-label={t(@locale, "New password")}
          placeholder={t(@locale, "12 or more characters")}
          minlength="12"
          required
        />
        <.roles locale={@locale} /><button>{t(@locale, "Save user")}</button>
      </form>
      <p :for={[name, role, mfa] <- @data.users}>
        {name} · {role} · {if mfa, do: t(@locale, "MFA enabled"), else: t(@locale, "Password only")}
        <button
          phx-click="account"
          phx-value-action="delete"
          phx-value-name={name}
          data-confirm={t(@locale, "Remove this user?")}
        >
          {t(@locale, "Remove")}
        </button>
      </p>
    </section>
    <section>
      <h2>{t(@locale, "Set up or rotate MFA")}</h2>
      <p>
        {t(
          @locale,
          "Use a managed account and its authenticator code. Requires a persistent SECRET_KEY_BASE. Saving revokes all sessions for that user."
        )}
      </p>
      <form phx-submit="account" data-confirm={t(@locale, "Replace this user's authenticator?")}>
        <input type="hidden" name="action" value="factor" />
        <input name="name" aria-label={t(@locale, "Managed account")} required />
        <input
          type="password"
          name="secret"
          autocomplete="off"
          aria-label={t(@locale, "32-character Base32 secret")}
          minlength="32"
          maxlength="32"
          required
        />
        <input
          type="password"
          name="code"
          autocomplete="one-time-code"
          aria-label={t(@locale, "Verification code")}
          required
        />
        <label>
          {t(
            @locale,
            "Up to ten single-use codes. Save each 32-digit random hex value and separate them with commas."
          )}
          <input type="password" name="recovery_code" autocomplete="off" maxlength="400" />
        </label>
        <button>{t(@locale, "Verify and save")}</button>
      </form>
    </section>
    <section>
      <h2>{t(@locale, "Active browser sessions")}</h2>
      <p :for={[id, name, expires] <- @data.sessions}>
        {name} {t(@locale, "· expires")} {DateTime.from_unix!(expires)}
        <button
          phx-click="account"
          phx-value-action="revoke"
          phx-value-id={id}
          data-confirm={t(@locale, "Revoke session?")}
        >
          {t(@locale, "Revoke session")}
        </button>
      </p>
    </section>
    <section>
      <h2>{t(@locale, "API keys")}</h2>
      <p>
        {t(@locale, "Generate a random token using")} <code>openssl rand -hex 32</code>{t(
          @locale,
          ". Use the same key name to rotate it."
        )}
      </p>
      <form
        id="key-form"
        phx-submit="account"
        data-confirm={t(@locale, "Set or replace this API key?")}
      >
        <input type="hidden" name="action" value="key" />
        <input
          name="name"
          aria-label={t(@locale, "Key name")}
          placeholder={t(@locale, "Key name")}
          required
        />
        <input
          type="password"
          name="token"
          aria-label={t(@locale, "New token")}
          placeholder={t(@locale, "Random token")}
          autocomplete="new-password"
          required
          minlength="32"
        />
        <label>
          {t(@locale, "Expires in")}<select name="days"><option
              :for={n <- [1, 7, 30, 90]}
              value={n}
              selected={n == 30}
            >{n} {t(@locale, "days")}</option></select>
        </label>
        <.roles locale={@locale} /><button>{t(@locale, "Save key")}</button>
      </form>
      <p :for={[name, role, expiry] <- @data.keys}>
        {name} · {role} · {expiry || t(@locale, "Legacy key without expiry")}
        <button
          phx-click="account"
          phx-value-action="drop"
          phx-value-name={name}
          data-confirm={t(@locale, "Revoke this key?")}
        >
          {t(@locale, "Revoke key")}
        </button>
      </p>
    </section>
    """
  end

  defp roles(assigns) do
    assigns = Map.put_new(assigns, :locale, "en")

    ~H"""
    <label>
      {t(@locale, "Role")}
      <select name="role">
        <option value="viewer">{t(@locale, "viewer")}</option>
        <option value="operator">{t(@locale, "operator")}</option>
      </select>
    </label>
    """
  end
end
