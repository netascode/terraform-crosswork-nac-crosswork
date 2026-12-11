import json
import re


class Filter:
    name = "normalize_jmes"

    @classmethod
    def filter(cls, value):
        """
        JINJA Filter to
        1) write a value as a JMESPath literal (JSON in backticks), so a quote or a backslash in it cannot break the expression.
        2) escape the literal for a Robot Framework argument: backslashes, variables and runs of spaces.
        """
        literal = (
            "`" + json.dumps(str(value), ensure_ascii=False).replace("`", "\\`") + "`"
        )
        literal = literal.replace("\\", "\\\\")
        literal = re.sub(r"([$@&%])\{", r"\\\1{", literal)
        return re.sub(r" {2,}", lambda match: "\\ " * len(match.group(0)), literal)
