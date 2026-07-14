"""
jira_dropdown.py

Connect to a Jira Cloud instance and append a new option to a
dropdown (Select List) custom field.

In Jira, a "dropdown" is a custom field of type:
  - Select List (single choice)
  - Select List (multiple choices)
Its selectable options live inside a *field context*. To add a new
choice you POST an option to that context.

Docs:
  https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-custom-field-options/

Requirements:
  pip install requests
"""

from typing import Optional

import requests
from requests.auth import HTTPBasicAuth


class JiraClient:
    def __init__(
        self,
        base_url: str,
        email: str,
        api_token: str,
        timeout: int = 30,
    ):
        if not (base_url and email and api_token):
            raise ValueError("base_url, email and api_token are all required.")

        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.session = requests.Session()
        self.session.auth = HTTPBasicAuth(email, api_token)
        self.session.headers.update(
            {"Accept": "application/json", "Content-Type": "application/json"}
        )

    def _url(self, path: str) -> str:
        return f"{self.base_url}/rest/api/3/{path.lstrip('/')}"

    def verify_connection(self) -> dict:
        """Confirm the credentials work; returns the current user."""
        resp = self.session.get(self._url("myself"), timeout=self.timeout)
        resp.raise_for_status()
        return resp.json()

    def get_contexts(self, field_id: str) -> list[dict]:
        """
        List the contexts for a custom field.

        field_id looks like 'customfield_10050'. Each context has its own
        set of options, so you need the right context id before adding one.
        """
        contexts, start = [], 0
        while True:
            resp = self.session.get(
                self._url(f"field/{field_id}/context"),
                params={"startAt": start, "maxResults": 50},
                timeout=self.timeout,
            )
            resp.raise_for_status()
            data = resp.json()
            contexts.extend(data.get("values", []))
            if data.get("isLast", True):
                break
            start += data.get("maxResults", 50)
        return contexts

    def get_options(self, field_id: str, context_id: int) -> list[dict]:
        """List existing options for a field context (handy to avoid dupes)."""
        options, start = [], 0
        while True:
            resp = self.session.get(
                self._url(f"field/{field_id}/context/{context_id}/option"),
                params={"startAt": start, "maxResults": 100},
                timeout=self.timeout,
            )
            resp.raise_for_status()
            data = resp.json()
            options.extend(data.get("values", []))
            if data.get("isLast", True):
                break
            start += data.get("maxResults", 100)
        return options

    def append_dropdown_option(
        self,
        field_id: str,
        value: str,
        context_id: Optional[int] = None,
        skip_if_exists: bool = True,
        disabled: bool = False,
    ) -> dict:
        """
        Append a new option (choice) to a dropdown custom field.

        Args:
            field_id:   e.g. 'customfield_10050'
            value:      the new choice to add
            context_id: which context to add it to. If omitted and the field
                        has exactly one context, that one is used.
            skip_if_exists: don't re-add a value that's already present.
            disabled:   add the option but keep it non-selectable.

        Returns:
            The created option dict (or the existing one if already present).
        """
        # Resolve the context if not given.
        if context_id is None:
            contexts = self.get_contexts(field_id)
            if len(contexts) != 1:
                raise ValueError(
                    f"Field {field_id} has {len(contexts)} contexts; "
                    f"pass context_id explicitly. Contexts: "
                    f"{[(c['id'], c['name']) for c in contexts]}"
                )
            context_id = int(contexts[0]["id"])

        if skip_if_exists:
            for opt in self.get_options(field_id, context_id):
                if opt.get("value") == value:
                    return opt  # already there

        resp = self.session.post(
            self._url(f"field/{field_id}/context/{context_id}/option"),
            json={"options": [{"value": value, "disabled": disabled}]},
            timeout=self.timeout,
        )
        resp.raise_for_status()
        created = resp.json().get("options", [])
        return created[0] if created else {}


if __name__ == "__main__":
    # Example usage — pass in whatever you've already pulled from your env.
    jira = JiraClient(
        base_url="https://your-domain.atlassian.net",
        email="you@example.com",
        api_token="your-api-token",
    )

    me = jira.verify_connection()
    print(f"Connected as: {me.get('displayName')} ({me.get('emailAddress')})")

    FIELD_ID = "customfield_10050"   # <-- your dropdown field id
    NEW_VALUE = "In Review"          # <-- the option to append

    option = jira.append_dropdown_option(FIELD_ID, NEW_VALUE)
    print(f"Option ready: id={option.get('id')} value={option.get('value')!r}")
