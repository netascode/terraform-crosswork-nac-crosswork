"""Compare the permissions of a role in the data model with the role on the controller.

The library only works on JSON that the suite has read from the controller, it sends no request. The names of the
model (dash-case, as the Roles page shows them in lower case) are matched to the controller's own catalog, the access
words become the letters R, W and D, and the stored HTTP methods become letters again: GET is R, PUT and PATCH are W
and DELETE is D. POST is ignored, because Crosswork stores a read grant as GET and POST.
"""

import html
import re

from robot.api.deco import keyword, library

ORDER = "RWD"
ACCESS_LETTERS = {"read": "R", "write": "W", "delete": "D"}

# Grants that Crosswork adds to every role: the Know my role read, Password Change and User Selected Preferences
# APIs, and a delete limited to some URLs on the topology visualisation API.
BASE_GRANTS = {
    "aaa_cw_role_read": "R",
    "aaa_cwpassword": "RW",
    "aaa_selected_pref": "RW",
}
TOPOLOGY_API = "cw-topo-visualization"

# Crosswork selects View Audit Logs when Export Audit Logs is selected alone.
IMPLIED_TASKS = {"export-audit-logs": {"view-audit-logs"}}


def normalize(text):
    """Lower case, no HTML escapes, every run of other characters one dash, no dash at the ends."""
    return re.sub(r"[^a-z0-9]+", "-", html.unescape(text).lower()).strip("-")


def merge(first, second):
    return "".join(letter for letter in ORDER if letter in first or letter in second)


def letters_from_access(access):
    return "".join(
        letter
        for letter in ORDER
        if letter in {ACCESS_LETTERS[word] for word in access.split("-")}
    )


def letters_from_methods(methods):
    out = ""
    if "GET" in methods:
        out += "R"
    if "PUT" in methods or "PATCH" in methods:
        out += "W"
    if "DELETE" in methods:
        out += "D"
    return out


@library(scope="GLOBAL")
class CrossworkRoles:
    @keyword("Get Role Permission Differences")
    def get_role_permission_differences(
        self, api_catalog, task_catalog, task_needs, role, entries, tasks, role_tasks
    ):
        """Return the differences between a modelled role and the role on the controller.

        Arguments, all read from the controller except entries and tasks:
        api_catalog   GET /crosswork/aaa/v2/api: category -> [{api_id, name}]
        task_catalog  GET /crosswork/aaa/v1/task/admin: the groups of tasks with their items
        task_needs    GET /crosswork/aaa/v1/taskAPIPermission/admin: task id -> {apiIds: {api id: letters}}
        role          the role from GET /crosswork/aaa/v1/role
        entries       the api_permissions of the model: {category|task, access}
        tasks         the task_permissions of the model (names)
        role_tasks    GET /crosswork/aaa/v1/task/<role>: the tasks of the role on the controller

        Returns a dictionary of lists of strings: unknown, api_permissions, unexpected_grants, task_permissions.
        """
        names, categories, rows = {}, {}, {}
        for category, items in api_catalog.items():
            for item in items:
                names[item["api_id"]] = item["name"]
                categories.setdefault(normalize(category), []).append(item["api_id"])
                rows.setdefault(normalize(item["name"]), []).append(item["api_id"])
        task_ids = {
            normalize(item["name"]): item["id"]
            for group in task_catalog
            for item in group["items"]
        }
        task_names = {
            item["id"]: normalize(item["name"])
            for group in task_catalog
            for item in group["items"]
        }

        unknown, expected = [], {}
        for entry in entries:
            if "category" in entry:
                label, ids = (
                    "category " + entry["category"],
                    categories.get(entry["category"], []),
                )
            else:
                label, ids = "task " + entry["task"], rows.get(entry["task"], [])
            if not ids:
                unknown.append(label)
            for api_id in ids:
                expected[api_id] = merge(
                    expected.get(api_id, ""), letters_from_access(entry["access"])
                )
        modelled_tasks = []
        for name in tasks:
            task_id = task_ids.get(name)
            if task_id is None:
                unknown.append("task permission " + name)
                continue
            modelled_tasks.append(task_id)
            # Crosswork refuses a task whose APIs the role lacks, so the APIs a task needs are granted with it
            for api_id, letters in (
                task_needs.get(task_id, {}).get("apiIds", {}).items()
            ):
                expected[api_id] = merge(expected.get(api_id, ""), "".join(letters))

        actual = {}
        for api_id, grant in role.get("access_rights", {}).items():
            methods = {
                method
                for url in grant.get("allowed_urls", [])
                for method in url.get("methods", [])
            }
            actual[api_id] = letters_from_methods(methods)

        differences, unexpected = [], []
        for api_id, want in sorted(expected.items()):
            have = actual.get(api_id, "")
            want = merge(want, BASE_GRANTS.get(api_id, ""))
            if api_id == TOPOLOGY_API and "D" not in want:
                have = have.replace("D", "")
            if want != have:
                differences.append(
                    f"{names.get(api_id, api_id)} ({api_id}): expected '{want}' and got '{have}'"
                )
        for api_id, have in sorted(actual.items()):
            if api_id in expected:
                continue
            allowed = BASE_GRANTS.get(api_id, "")
            if api_id == TOPOLOGY_API:
                have = have.replace("D", "")
            if "".join(letter for letter in have if letter not in allowed):
                unexpected.append(
                    f"{names.get(api_id, api_id)} ({api_id}): '{have}' on the controller, not caused by the model"
                )

        enabled = {
            item["id"]
            for group in role_tasks
            for item in group["items"]
            if item["enabled"]
        }
        implied = set()
        for name in tasks:
            implied |= IMPLIED_TASKS.get(name, set())
        wanted = set(modelled_tasks)
        task_differences = [
            f"{task_names[i]}: modelled and not enabled"
            for i in sorted(wanted - enabled)
        ]
        task_differences += [
            f"{task_names.get(i, i)}: enabled and not modelled"
            for i in sorted(enabled - wanted)
            if task_names.get(i) not in implied
        ]
        return {
            "unknown": unknown,
            "api_permissions": differences,
            "unexpected_grants": unexpected,
            "task_permissions": task_differences,
        }
