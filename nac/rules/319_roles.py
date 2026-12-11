from nac_validate import RuleBase, Violation


class Rule(RuleBase):
    id = "319"
    description = "Verify roles have permissions"
    severity = "HIGH"

    title = "ROLE WITHOUT PERMISSIONS"
    affected_items_label = "Roles"
    explanation = """\
A role with neither api_permissions nor task_permissions grants no access."""
    recommendation = """\
Give the role at least one API or task permission:

  crosswork:
    administration:
      roles:
        - name: OPERATOR
          api_permissions:
            - category: inventory
              access: read"""

    @classmethod
    def match(cls, inventory):
        violations = []
        crosswork = inventory.get("crosswork") or {}
        for role in (crosswork.get("administration") or {}).get("roles") or []:
            if not role.get("api_permissions") and not role.get("task_permissions"):
                violations.append(
                    Violation(
                        message="no permissions set",
                        path=f"crosswork.administration.roles[name={role.get('name')}]",
                        details={"name": role.get("name")},
                    )
                )
        return violations
