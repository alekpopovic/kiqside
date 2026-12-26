defmodule Kiqside.Web.Admin do
  use Phoenix.Component

  def render(assigns) do
    ~H"""
    <section>
      <h2>Managed users</h2>
      <p>
        Use an existing managed name to reset a password or change its role. Environment accounts are managed separately.
      </p>
      <form
        id="user-form"
        phx-submit="account"
        data-confirm="Save this user and revoke their previous sessions?"
      >
        <input type="hidden" name="action" value="user" />
        <input
          name="name"
          aria-label="Account name"
          placeholder="Account name"
          required
          maxlength="64"
        />
        <input
          type="password"
          name="password"
          autocomplete="new-password"
          aria-label="New password"
          placeholder="12 or more characters"
          minlength="12"
          required
        />
        <.roles /><button>Save user</button>
      </form>
      <p :for={[name, role, mfa] <- @data.users}>
        {name} · {role} · {if mfa, do: "MFA enabled", else: "Password only"}
        <button
          phx-click="account"
          phx-value-action="delete"
          phx-value-name={name}
          data-confirm="Remove this user?"
        >
          Remove
        </button>
      </p>
    </section>
    <section>
      <h2>Set up or rotate MFA</h2>
      <p>
        Use a managed account and its authenticator code. Requires a persistent SECRET_KEY_BASE. Saving revokes all sessions for that user.
      </p>
      <form phx-submit="account" data-confirm="Replace this user's authenticator?">
        <input type="hidden" name="action" value="factor" />
        <input name="name" aria-label="Managed account" required />
        <input
          type="password"
          name="secret"
          autocomplete="off"
          aria-label="32-character Base32 secret"
          minlength="32"
          maxlength="32"
          required
        />
        <input
          type="password"
          name="code"
          autocomplete="one-time-code"
          aria-label="Verification code"
          required
        />
        <label>
          Optional single-use recovery code. Save 32 random hex digits in your password manager.
          <input type="password" name="recovery_code" autocomplete="off" pattern="[0-9A-Fa-f]{32}" />
        </label>
        <button>Verify and save</button>
      </form>
    </section>
    <section>
      <h2>Active browser sessions</h2>
      <p :for={[id, name, expires] <- @data.sessions}>
        {name} · expires {DateTime.from_unix!(expires)}
        <button
          phx-click="account"
          phx-value-action="revoke"
          phx-value-id={id}
          data-confirm="Revoke session?"
        >
          Revoke session
        </button>
      </p>
    </section>
    <section>
      <h2>API keys</h2>
      <p>
        Generate a random token using <code>openssl rand -hex 32</code>. Use the same key name to rotate it.
      </p>
      <form id="key-form" phx-submit="account" data-confirm="Set or replace this API key?">
        <input type="hidden" name="action" value="key" />
        <input name="name" aria-label="Key name" placeholder="Key name" required />
        <input
          type="password"
          name="token"
          aria-label="New token"
          placeholder="Random token"
          autocomplete="new-password"
          required
          minlength="32"
        />
        <label>
          Expires in<select name="days"><option
              :for={n <- [1, 7, 30, 90]}
              value={n}
              selected={n == 30}
            >{n} days</option></select>
        </label>
        <.roles /><button>Save key</button>
      </form>
      <p :for={[name, role, expiry] <- @data.keys}>
        {name} · {role} · {expiry || "Legacy key without expiry"}
        <button
          phx-click="account"
          phx-value-action="drop"
          phx-value-name={name}
          data-confirm="Revoke this key?"
        >
          Revoke key
        </button>
      </p>
    </section>
    """
  end

  defp roles(assigns) do
    ~H"""
    <label>
      Role
      <select name="role">
        <option>viewer</option>
        <option>operator</option>
      </select>
    </label>
    """
  end
end
