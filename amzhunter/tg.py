#!/usr/bin/env python3
"""Send amzhunter niche reports to the Telegram group: the summary, then one photo per passing keyword
with its numbers as the caption (Hermes delivers text well but cannot caption a photo).

stdin = `amzdb.py report --json`. The bot token is the shared default bot's (~/.hermes/.env) and the chat
is amzhunter's home channel (~/.hermes/profiles/amzhunter/.env). Never prints the token.
Exit 1 when Telegram refused anything (the pipeline then prints the report for Hermes to deliver).
"""
import json
import os
import sys
import urllib.request
import uuid


def env(path, key):
    for line in open(os.path.expanduser(path), encoding="utf-8"):
        if line.startswith(key + "="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    sys.exit("ERROR: %s missing in %s" % (key, path))


TOKEN = env("~/.hermes/.env", "TELEGRAM_BOT_TOKEN")
CHAT = env("~/.hermes/profiles/amzhunter/.env", "TELEGRAM_HOME_CHANNEL")


def call(method, fields, photo=None):
    url = "https://api.telegram.org/bot%s/%s" % (TOKEN, method)
    if photo:
        b = uuid.uuid4().hex
        body = b"".join(b'--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (
            b.encode(), k.encode(), str(v).encode()) for k, v in fields.items())
        body += b'--%s\r\nContent-Disposition: form-data; name="photo"; filename="p.jpg"\r\nContent-Type: image/jpeg\r\n\r\n' % b.encode()
        body += open(photo, "rb").read() + b"\r\n--%s--\r\n" % b.encode()
        req = urllib.request.Request(url, body, {"Content-Type": "multipart/form-data; boundary=" + b})
    else:
        req = urllib.request.Request(url, json.dumps(fields).encode(), {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r).get("result") or False
    except Exception as e:  # noqa: BLE001 - report and keep sending the rest
        print("telegram %s failed: %s" % (method, str(e).replace(TOKEN, "***")[:200]), file=sys.stderr)
        return False


def main():
    raw = sys.stdin.read().strip()
    ok = True
    for rep in json.loads(raw) if raw else []:
        if rep["text"]:   # only the seasonal list; a niche with nothing to show sends nothing
            ok &= bool(call("sendMessage", {"chat_id": CHAT, "text": rep["text"], "parse_mode": "HTML",
                                       "disable_web_page_preview": True}))
        for c in rep["cards"]:
            if c["img"] and os.path.isfile(c["img"]):
                sent = call("sendPhoto", {"chat_id": CHAT, "caption": c["caption"], "parse_mode": "HTML"}, c["img"])
            else:
                sent = call("sendMessage", {"chat_id": CHAT, "text": c["caption"] + "\n(مفيش صورة)",
                                            "parse_mode": "HTML"})
            ok &= bool(sent)
            # the product's other keywords as a reply under its card (owner, 2026-12-06); a failure is only
            # logged, because a report that fails is sent again and its cards would repeat
            if sent and c.get("names"):
                call("sendMessage", {"chat_id": CHAT, "text": c["names"], "parse_mode": "HTML",
                                     "reply_to_message_id": sent["message_id"]})
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
