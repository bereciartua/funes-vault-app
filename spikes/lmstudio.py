"""A local LM Studio chat model for the spike harnesses, sent exactly what Funes's OpenAICompatibleClient sends
(FunesCore/Models/HTTPProviders.swift): model, max_tokens, a system and a user message, and the schema as
`response_format: json_schema` (strict). No temperature, no reasoning setting: the server's and the model's defaults, as
in the app. The app sends the task's own limit as `max_tokens` (4,096 for extraction, decisions, tidy-up and Facts; 1,024 for
an answer), and a reasoning model's thinking counts against it. To measure quality and that limit apart, the harness sends
FUNES_LMSTUDIO_MAX_TOKENS (default 16,384) and marks each call whose output went over the app's limit (`overAppLimit`):
the app would have got a cut-off answer there. A call cut off even here fails (errorKind "length").

    FUNES_LMSTUDIO_BASE   the server (default http://127.0.0.1:1234/v1, LM Studio's default port)
    FUNES_LMSTUDIO_MODEL  the chat model (default qwen/qwen4-35b-a3b)
    FUNES_LMSTUDIO_MAX_TOKENS  the max_tokens sent (default 16384)

Returns the harnesses' {ok, content, errorKind, error, promptTokens, outputTokens, reasoningTokens, ms}."""
import json
import os
import time
import urllib.error
import urllib.request

BASE = os.environ.get("FUNES_LMSTUDIO_BASE", "http://127.0.0.1:1234/v1").rstrip("/")
MODEL = os.environ.get("FUNES_LMSTUDIO_MODEL", "qwen/qwen4-35b-a3b")


class LMStudio:
    name = "lmstudio"
    kind = "local"

    def __init__(self, model=MODEL, app_limit=4096, timeout=600, schema_name="output"):
        self.model = model
        self.app_limit = app_limit
        self.max_tokens = int(os.environ.get("FUNES_LMSTUDIO_MAX_TOKENS", "16384"))
        self.timeout = timeout
        self.schema_name = schema_name
        self.label = f"LM Studio {model}"

    def generate(self, instructions, prompt, schema):
        body = {"model": self.model, "max_tokens": self.max_tokens,
                "messages": [{"role": "system", "content": instructions}, {"role": "user", "content": prompt}],
                "response_format": {"type": "json_schema",
                                    "json_schema": {"name": self.schema_name, "strict": True, "schema": schema}}}
        start = time.time()
        try:
            req = urllib.request.Request(f"{BASE}/chat/completions", data=json.dumps(body).encode(),
                                         headers={"Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                r = json.loads(resp.read())
        except urllib.error.HTTPError as e:
            return {"ok": False, "errorKind": "http", "error": f"{e.code} {e.read()[:300]!r}",
                    "ms": int((time.time() - start) * 1000)}
        except Exception as e:  # noqa: BLE001 - recorded as a failure
            return {"ok": False, "errorKind": "http", "error": str(e)[:300], "ms": int((time.time() - start) * 1000)}
        ms = int((time.time() - start) * 1000)
        usage = r.get("usage") or {}
        out = {"ok": True, "ms": ms, "model": r.get("model"), "promptTokens": usage.get("prompt_tokens"),
               "outputTokens": usage.get("completion_tokens"),
               "reasoningTokens": (usage.get("completion_tokens_details") or {}).get("reasoning_tokens"),
               "appLimit": self.app_limit, "overAppLimit": (usage.get("completion_tokens") or 0) > self.app_limit}
        choice = (r.get("choices") or [{}])[0]
        msg = choice.get("message") or {}
        if choice.get("finish_reason") == "length":
            out.update(ok=False, errorKind="length", error=f"cut off at max_tokens={self.max_tokens}")
            return out
        if msg.get("refusal"):
            out.update(ok=False, errorKind="refusal", error=str(msg["refusal"])[:300])
            return out
        try:
            out["content"] = json.loads(msg["content"])
        except (json.JSONDecodeError, KeyError, TypeError):
            out.update(ok=False, errorKind="json", error=str(msg.get("content"))[:300])
        return out
