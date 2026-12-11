"""Compare a Device notification policy of the data model with the policy on the controller.

The controller stores a Device policy as a Lisp criteria and one rule per receiver. The library only works on JSON that the
suite has read from the controller, it sends no request. It reads the criteria itself (it does not share code with the
provider), so a wrong write by the provider cannot hide behind a wrong read.

A value of the model reaches the library as a JMESPath literal written by the normalize_jmes filter (JSON in backticks), so that a
quote, a backslash or a run of spaces in a name survives the Robot argument.
"""

import json
import re

from robot.api.deco import keyword, library

SEVERITIES = ("critical", "major", "minor", "warning", "information")
DELIVERY = "(or (notificationDeliveryMechanismNE 8 9))"
TOKEN = re.compile(r"\s*(\(|\)|'[^']*'|[^\s()']+)")


def literal(value):
    """The text of a normalize_jmes literal."""
    text = str(value)
    if text.startswith("`") and text.endswith("`"):
        return json.loads(text[1:-1].replace("\\`", "`"))
    return text


def parse_tree(text):
    """Read atoms, 'quoted' strings and lists; fail on anything else."""
    tokens = []
    position = 0
    text = text.strip()
    while position < len(text):
        match = TOKEN.match(text, position)
        if not match:
            raise ValueError("cannot read the criteria at: " + text[position:])
        tokens.append(match.group(1))
        position = match.end()
    stack = [[]]
    for token in tokens:
        if token == "(":
            stack.append([])
        elif token == ")":
            if len(stack) < 2:
                raise ValueError("unbalanced criteria")
            node = stack.pop()
            stack[-1].append(node)
        elif token.startswith("'"):
            stack[-1].append(("quoted", token[1:-1]))
        else:
            stack[-1].append(token)
    if len(stack) != 1 or len(stack[0]) != 1:
        raise ValueError("unbalanced criteria")
    return stack[0][0]


def head(node):
    return (
        node[0]
        if isinstance(node, list) and node and isinstance(node[0], str)
        else None
    )


def values(node):
    return [item[1] for item in node[1:] if isinstance(item, tuple)]


def canonical(severities, category, event_types):
    return {
        "severities": sorted(set(severities)),
        "category": category or "",
        "event_types": sorted(set(event_types)),
    }


@library(scope="GLOBAL")
class CrossworkNotificationPolicies:
    @keyword("Expected Device Filter")
    def expected_device_filter(self, severities, category, event_types):
        """A filter of the model: severities are names, category and event_types are normalize_jmes literals."""
        return canonical(
            [str(item) for item in severities],
            literal(category) if category else "",
            [literal(item) for item in event_types],
        )

    @keyword("Decode Literals")
    def decode_literals(self, items):
        """The names of the model, written by the normalize_jmes filter, as plain strings."""
        return [literal(item) for item in items]

    @keyword("Read Device Criteria")
    def read_device_criteria(self, criteria):
        """The filters (any order) and the group id of a stored criteria; the filters are None when they cannot be read."""
        try:
            root = parse_tree(criteria)
        except ValueError:
            return {"filters": None, "group": ""}
        group = ""
        filter_node = None
        delivery = 0
        ok = head(root) == "and"
        for child in root[1:] if ok else []:
            if head(child) == "deviceGroup" and len(values(child)) == 1:
                group = values(child)[0]
            elif (
                head(child) == "or"
                and len(child) == 2
                and head(child[1]) == "notificationDeliveryMechanismNE"
            ):
                delivery += 1
            elif head(child) == "or" and filter_node is None:
                filter_node = child
            else:
                ok = False
        if not ok or delivery != 1 or filter_node is None:
            return {"filters": None, "group": group}
        filters = []
        for node in filter_node[1:]:
            if head(node) != "and":
                return {"filters": None, "group": group}
            severities, categories, event_types = [], [], []
            for term in node[1:]:
                kind = head(term)
                if kind == "severity":
                    severities += [item.lower() for item in values(term)]
                elif kind == "category":
                    categories += values(term)
                elif kind == "eventType":
                    event_types += values(term)
                else:
                    return {"filters": None, "group": group}
            if len(categories) > 1:
                return {"filters": None, "group": group}
            filters.append(
                canonical(severities, categories[0] if categories else "", event_types)
            )
        return {"filters": filters, "group": group}

    @keyword("Filters Should Match")
    def filters_should_match(self, expected, actual, msg=""):
        """The filters are the same in any order."""
        key = lambda item: json.dumps(item, sort_keys=True)  # noqa: E731
        if actual is None:
            raise AssertionError(
                f"{msg} expected: '{expected}' and the criteria cannot be read"
            )
        if sorted(expected, key=key) != sorted(actual, key=key):
            raise AssertionError(f"{msg} expected: '{expected}' and got: '{actual}'")

    @keyword("Device Policy Receivers")
    def device_policy_receivers(self, rules):
        """The trap and the syslog receivers of the rules of a policy, and whether every rule holds the same criteria."""
        traps, syslogs, criteria = set(), set(), set()
        for rule in rules or []:
            criteria.add(rule.get("criteria"))
            for action in rule.get("actions", []):
                for pattern, target in (
                    (r"^\(sendTrap '(.*)'\)$", traps),
                    (r"^\(sendSyslog '(.*)'\)$", syslogs),
                ):
                    match = re.match(pattern, action)
                    if match:
                        target.add(match.group(1))
        return {
            "trap": sorted(traps),
            "syslog": sorted(syslogs),
            "criteria": sorted(criteria),
        }
