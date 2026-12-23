#!/usr/bin/env python3
"""Validate Chapter 01 dialogue graphs, localization keys, playability, and unslop rules.

Uses the exact validate_graph() and sandboxed ast expression evaluator pattern
from the dialogue-systems skill reference.
"""

from __future__ import annotations

import ast
import json
import operator as op
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GRAPHS_PATH = ROOT / "data" / "dialogue" / "ch01_graphs.json"
STRINGS_PATH = ROOT / "data" / "dialogue" / "strings_en.json"

_BIN = {ast.Add: op.add, ast.Sub: op.sub, ast.Mult: op.mul, ast.Div: op.truediv, ast.Mod: op.mod}
_CMP = {
    ast.Eq: op.eq, ast.NotEq: op.ne, ast.Lt: op.lt, ast.LtE: op.le,
    ast.Gt: op.gt, ast.GtE: op.ge,
}
_BOOL = {ast.And: all, ast.Or: any}

BANNED_SLOP_TERMS = [
    "additionally", "crucial", "delve", "enhance", "foster", "landscape",
    "pivotal", "showcase", "testament", "underscore", "vibrant", "substrate",
    "vector", "nexus", "paradigm", "scaffolding", "tapestry", "symphony",
    "abyssal echoes", "whisper of eternity", "leverage", "utilize",
    "harness", "ratchet", "flywheel",
]


def evaluate(expr, variables):
    if expr is None or expr == "":
        return True

    def ev(node):
        if isinstance(node, ast.Expression):
            return ev(node.body)
        if isinstance(node, ast.Constant):
            return node.value
        if isinstance(node, ast.Name):
            return variables[node.id]
        if isinstance(node, ast.BoolOp):
            return _BOOL[type(node.op)](ev(v) for v in node.values)
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.Not):
            return not ev(node.operand)
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
            return -ev(node.operand)
        if isinstance(node, ast.BinOp):
            return _BIN[type(node.op)](ev(node.left), ev(node.right))
        if isinstance(node, ast.Compare):
            left = ev(node.left)
            res = True
            for o, c in zip(node.ops, node.comparators):
                right = ev(c)
                res = res and _CMP[type(o)](left, right)
                left = right
            return res
        raise ValueError(f"unsupported expression node: {type(node).__name__}")

    return ev(ast.parse(expr, mode="eval"))


def normalize_expr_for_python(expr: str) -> str:
    s = re.sub(r"\btrue\b", "True", expr)
    s = re.sub(r"\bfalse\b", "False", s)
    return s


def validate_graph(graph_id: str, graph: dict, strings: dict) -> tuple[list[str], int]:
    problems: list[str] = []
    nodes = graph.get("nodes", {})
    declared = set(graph.get("vars", {}))

    def check_expr(where: str, expr) -> None:
        if not isinstance(expr, str) or expr == "":
            return
        py_expr = normalize_expr_for_python(expr)
        try:
            tree = ast.parse(py_expr, mode="eval")
        except SyntaxError as exc:
            problems.append(f"{graph_id}.{where}: cannot parse {expr!r}: {exc.msg}")
            return
        for name in {n.id for n in ast.walk(tree) if isinstance(n, ast.Name)} - declared:
            problems.append(f"{graph_id}.{where}: undeclared variable {name!r}")

    def check_sets(where: str, sets: dict) -> None:
        for var, expr in sets.items():
            if var not in declared:
                problems.append(f"{graph_id}.{where}: sets undeclared variable {var!r}")
            if isinstance(expr, str):
                check_expr(f"{where} set {var}", expr)

    def check_key(where: str, key: str) -> None:
        if not key or key not in strings or not str(strings[key]).strip():
            problems.append(f"{graph_id}.{where}: missing or empty string key {key!r}")

    if graph.get("start") not in nodes:
        problems.append(f"{graph_id}: start node {graph.get('start')!r} does not exist")

    for node_id, node in nodes.items():
        exits = [k for k in ("choices", "next", "end") if node.get(k)]
        if len(exits) != 1:
            problems.append(f"{graph_id}.{node_id}: needs exactly one of choices/next/end, has {exits or 'none'}")
        check_sets(node_id, node.get("set", {}))
        if node.get("speaker"):
            check_key(f"{node_id}.speaker", node["speaker"])
        if node.get("line"):
            check_key(f"{node_id}.line", node["line"])
        if node.get("next") and node["next"] not in nodes:
            problems.append(f"{graph_id}.{node_id}: next {node['next']!r} does not exist")
        for i, choice in enumerate(node.get("choices", [])):
            where = f"{node_id}.choice[{i}]"
            if choice.get("to") not in nodes:
                problems.append(f"{graph_id}.{where}: target {choice.get('to')!r} does not exist")
            check_key(f"{where}.text", choice.get("text", ""))
            check_expr(f"{where}.if", choice.get("if"))
            check_sets(where, choice.get("set", {}))

    seen: set[str] = set()
    stack = [graph.get("start")]
    while stack:
        nid = stack.pop()
        if nid in seen or nid not in nodes:
            continue
        seen.add(nid)
        node = nodes[nid]
        stack += [c.get("to") for c in node.get("choices", [])] + [node.get("next")]
    for nid in nodes:
        if nid not in seen:
            problems.append(f"{graph_id}.{nid}: unreachable from start")
    return problems, len(nodes)


def walk_graph_profiles(graph_id: str, graph: dict) -> list[str]:
    problems: list[str] = []
    profiles = [
        {"name": "clean", "sanity": 100, "human_corpses": 0, "creature_corpses": 0, "shapeshift_count": 0, "seals": 0, "deaths": 0, "has_boss_key": False, "rat_king_dead": False, "assimilation_pct": 0, "p21_quarantine_log": False, "caches": 0},
        {"name": "assimilated", "sanity": 25, "human_corpses": 4, "creature_corpses": 3, "shapeshift_count": 6, "seals": 2, "deaths": 2, "has_boss_key": True, "rat_king_dead": True, "assimilation_pct": 82, "p21_quarantine_log": True, "caches": 1},
        {"name": "witness", "sanity": 80, "human_corpses": 0, "creature_corpses": 1, "shapeshift_count": 2, "seals": 3, "deaths": 1, "has_boss_key": True, "rat_king_dead": False, "assimilation_pct": 12, "p21_quarantine_log": True, "caches": 3},
        {"name": "low_sanity", "sanity": 20, "human_corpses": 0, "creature_corpses": 0, "shapeshift_count": 0, "seals": 0, "deaths": 3, "has_boss_key": False, "rat_king_dead": False, "assimilation_pct": 0, "p21_quarantine_log": False, "caches": 0},
    ]
    nodes = graph["nodes"]
    for prof in profiles:
        env = dict(graph.get("vars", {}))
        for k, v in prof.items():
            if k in env:
                env[k] = v
        cur_id = graph["start"]
        for _step in range(32):
            node = nodes[cur_id]
            for k, v in node.get("set", {}).items():
                env[k] = evaluate(normalize_expr_for_python(v), env) if isinstance(v, str) else v
            if node.get("end"):
                break
            if "choices" in node:
                shown = [c for c in node["choices"] if evaluate(normalize_expr_for_python(c.get("if", "")), env)]
                if not shown:
                    problems.append(f"{graph_id}[{prof['name']}].{cur_id}: zero visible choices")
                    break
                pick = shown[0]
                for k, v in pick.get("set", {}).items():
                    env[k] = evaluate(normalize_expr_for_python(v), env) if isinstance(v, str) else v
                cur_id = pick["to"]
            else:
                cur_id = node["next"]
        else:
            problems.append(f"{graph_id}[{prof['name']}]: exceeded 32 steps without reaching end")
    return problems


def lint_unslop(strings: dict) -> list[str]:
    violations: list[str] = []
    for key, val in strings.items():
        text = str(val)
        if not text.strip():
            violations.append(f"unslop.{key}: empty string")
        if "\u2014" in text:
            violations.append(f"unslop.{key}: contains em dash")
        if "\u2013" in text:
            violations.append(f"unslop.{key}: contains en dash")
        if "--" in text:
            violations.append(f"unslop.{key}: contains '--' dash")
        low = text.lower()
        for term in BANNED_SLOP_TERMS:
            if re.search(rf"\b{re.escape(term)}\b", low):
                violations.append(f"unslop.{key}: banned term {term!r}")
    return violations


def main() -> int:
    if not GRAPHS_PATH.is_file() or not STRINGS_PATH.is_file():
        print("FAIL: missing ch01_graphs.json or strings_en.json", file=sys.stderr)
        return 1
    data = json.loads(GRAPHS_PATH.read_text(encoding="utf-8"))
    strings = json.loads(STRINGS_PATH.read_text(encoding="utf-8"))
    graphs = data.get("graphs", {})
    if not graphs:
        print("FAIL: no graphs defined", file=sys.stderr)
        return 1

    all_problems: list[str] = []
    total_nodes = 0
    for gid, graph in graphs.items():
        probs, n_count = validate_graph(gid, graph, strings)
        total_nodes += n_count
        all_problems.extend(probs)
        if not probs:
            all_problems.extend(walk_graph_profiles(gid, graph))

    all_problems.extend(lint_unslop(strings))

    if all_problems:
        for p in all_problems:
            print(f"FAIL: {p}", file=sys.stderr)
        return 1

    print(f"DIALOGUE_VALID_OK: graphs={len(graphs)} nodes={total_nodes} strings={len(strings)} unslop=0_violations")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
