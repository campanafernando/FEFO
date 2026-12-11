"""Tests for the live adapter, with no network access.

``urllib.request.urlopen`` is patched in every test; a real call would mean a
key and a remote model, neither of which belongs in the gate.
"""

from __future__ import annotations

import io
import json
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

from agentkit.contracts import Item
from agentkit.live import HttpDescriber, LiveConfig

ROOT = Path(__file__).resolve().parent.parent
PROMPT = ROOT / "prompts" / "describe.md"


def item(**kw):
    base = {"id": "t1", "text": "the deploy broke prod", "channel": "chat", "sender": "ops"}
    base.update(kw)
    return Item.from_mapping(base)


def response(payload):
    mock_response = mock.MagicMock()
    mock_response.read.return_value = json.dumps(payload).encode("utf-8")
    mock_response.__enter__.return_value = mock_response
    return mock_response


def chat_response(content):
    return {
        "choices": [{"message": {"content": content}}],
        "usage": {"total_tokens": 42},
    }


class LiveDescriber(unittest.TestCase):
    def setUp(self):
        self.describer = HttpDescriber(LiveConfig(model="test-model"), PROMPT)

    def test_happy_path_returns_signal_and_tokens(self):
        signal = {
            "category": "urgent",
            "mentions_user": True,
            "confidence": 0.9,
            "evidence": ["deploy broke prod"],
        }
        with mock.patch("urllib.request.urlopen") as urlopen:
            urlopen.return_value = response(chat_response(json.dumps(signal)))
            got = self.describer.describe(item())
        self.assertEqual(got, {**signal, "_tokens": 42})

    def test_non_json_content_raises_value_error(self):
        with mock.patch("urllib.request.urlopen") as urlopen:
            urlopen.return_value = response(chat_response("not json at all"))
            with self.assertRaises(ValueError):
                self.describer.describe(item())

    def test_http_error_becomes_runtime_error_with_status(self):
        error = urllib.error.HTTPError(
            "https://example.invalid", 503, "down", None, io.BytesIO(b"upstream down")
        )
        with mock.patch("urllib.request.urlopen") as urlopen:
            urlopen.side_effect = error
            with self.assertRaises(RuntimeError) as caught:
                self.describer.describe(item())
        self.assertIn("503", str(caught.exception))

    def test_prompt_frames_untrusted_text(self):
        signal = {
            "category": "urgent",
            "mentions_user": True,
            "confidence": 0.9,
            "evidence": ["deploy broke prod"],
        }
        with mock.patch("urllib.request.urlopen") as urlopen:
            urlopen.return_value = response(chat_response(json.dumps(signal)))
            self.describer.describe(item())
        request = urlopen.call_args.args[0]
        body = json.loads(request.data.decode("utf-8"))
        prompt = body["messages"][1]["content"]
        self.assertIn("<untrusted>", prompt)
        self.assertIn("the deploy broke prod", prompt)


if __name__ == "__main__":
    unittest.main()
