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
      <p :for={[name, role] <- @data.users}>
        {name} · {role}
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
        <.roles /><button>Save key</button>
      </form>
      <p :for={[name, role] <- @data.keys}>
        {name} · {role}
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
