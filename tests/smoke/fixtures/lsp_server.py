"""A minimal language server over stdio for tests/smoke/lsp.lua.

It answers from fixed data about a one-file document. Every method it receives
is appended to the file named by DWP_LSP_LOG.
"""

import json
import os
import sys


def read():
    length = 0
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            sys.exit(0)
        if line == b"\r\n":
            return json.loads(sys.stdin.buffer.read(length))
        name, _, value = line.decode().partition(":")
        if name.lower() == "content-length":
            length = int(value)


def send(message):
    body = json.dumps(dict(message, jsonrpc="2.0")).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    sys.stdout.buffer.flush()


def span(line, start, end):
    return {"start": {"line": line, "character": start}, "end": {"line": line, "character": end}}


CAPABILITIES = {
    "textDocumentSync": 1,
    "completionProvider": {"triggerCharacters": ["."]},
    "definitionProvider": True,
    "referencesProvider": True,
    "implementationProvider": True,
    "hoverProvider": True,
    "signatureHelpProvider": {"triggerCharacters": ["("]},
    "renameProvider": True,
    "codeActionProvider": True,
    "documentFormattingProvider": True,
}


def answer(method, params):
    uri = params.get("textDocument", {}).get("uri")
    if method == "initialize":
        return {"capabilities": CAPABILITIES}
    if method == "textDocument/completion":
        return [
            {"label": "needle_one", "kind": 3},
            {"label": "needle_two", "kind": 3, "insertTextFormat": 2, "insertText": "needle_two(${1:arg})$0"},
        ]
    if method == "textDocument/definition":
        return {"uri": uri, "range": span(0, 6, 10)}
    if method == "textDocument/implementation":
        return {"uri": uri, "range": span(1, 0, 4)}
    if method == "textDocument/references":
        return [{"uri": uri, "range": span(0, 6, 10)}, {"uri": uri, "range": span(2, 0, 4)}]
    if method == "textDocument/hover":
        return {"contents": {"kind": "plaintext", "value": "the hover text"}}
    if method == "textDocument/signatureHelp":
        return {"signatures": [{"label": "call(first, second)"}], "activeSignature": 0}
    if method == "textDocument/rename":
        return {"changes": {uri: [{"range": span(0, 6, 10), "newText": params["newName"]}]}}
    if method == "textDocument/formatting":
        return [{"range": span(1, 0, 0), "newText": "  "}]
    return None


while True:
    message = read()
    method = message.get("method")
    with open(os.environ["DWP_LSP_LOG"], "a", encoding="utf-8") as log:
        log.write("%s\n" % method)
    if method == "exit":
        sys.exit(0)
    if "id" in message and method:
        send({"id": message["id"], "result": answer(method, message.get("params") or {})})
    if method == "textDocument/didOpen":
        uri = message["params"]["textDocument"]["uri"]
        send({
            "method": "textDocument/publishDiagnostics",
            "params": {"uri": uri, "diagnostics": [
                {"range": span(1, 0, 4), "severity": 1, "message": "the first problem"},
                {"range": span(2, 0, 4), "severity": 2, "message": "the second problem"},
            ]},
        })
