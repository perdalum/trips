"""Text-only conversion for the Org structures in the trips archive."""
import json
import re


def fenced(lines, language="text"):
    longest = max((len(t) for line in lines for t in re.findall(r"`+", line)), default=0)
    fence = "`" * max(3, longest + 1)
    return [fence + language, *lines, fence, ""]


INLINE = re.compile(
    r"\[\[([^\[\]]+)\](?:\[([^\[\]]+)\])?\]"
    r"|(?<![\w`])([=~])([^\s=~].*?)\3(?!\w)"
    r"|(?<![\w*/])([*/])([^\s*/].*?)\5(?![\w*/])"
    r"|(?:<|\[)(\d{4}-\d{2}-\d{2}) [A-Za-z]{2,3}(?:>|\])"
)


def inline(text):
    def replace(m):
        target, label, code, literal, marker, emphasis, date = m.groups()
        if target:
            url = target.removeprefix("file:")
            if "::" in url or any(c in url for c in "<>\n"):
                return m.group()
            return f"[{label or url}](<{url}>)"
        if code:
            length = max((len(r) for r in re.findall(r"`+", literal)), default=0)
            fence = "`" * (length + 1)
            pad = " " if "`" in literal else ""
            return f"{fence}{pad}{literal}{pad}{fence}"
        if marker:
            md = "**" if marker == "*" else "*"
            return md + emphasis + md
        return date
    return INLINE.sub(replace, text)


def body(lines, offset):
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        stripped = line.strip()
        begin = re.match(r"#\+begin_(\S+)(?:\s+(.*))?$", stripped, re.I)
        drawer = re.fullmatch(r":[\w@#%]+:", stripped) and stripped.upper() != ":END:"
        if begin or drawer:
            kind = begin[1].lower() if begin else "drawer"
            end = "#+end_" + kind if begin else ":end:"
            j = next((k for k in range(i, len(lines)) if lines[k].strip().lower() == end), None)
            if j is None:
                out.extend(fenced([line]))
                continue
            block = lines[i:j]
            if kind == "quote":
                out.extend(["> " + value if value else ">" for value in body(block, offset)])
                out.append("")
            elif kind == "src" and re.fullmatch(r"[\w.+-]+", begin[2] or ""):
                out.extend(fenced(block, begin[2]))
            elif kind == "example":
                out.extend(fenced(block))
            else:
                # Keep drawers, custom block names, source arguments and entire contents.
                out.extend(fenced([line, *block, lines[j]], "org"))
            i = j + 1
        elif (md := re.match(r"^\s*(`{3,}|~{3,})", line)):
            # Markdown samples already present in mixed Org/Markdown notes.
            out.append(line)
            while i < len(lines):
                sample = lines[i]
                out.append(sample)
                i += 1
                if re.fullmatch(re.escape(md[1][0]) + "{" + str(len(md[1])) + ",}", sample.strip()):
                    break
        elif (heading := re.match(r"^(\*+)\s+(.*)$", line)):
            out.append("#" * min(6, len(heading[1]) + offset) + " " + inline(heading[2]))
        elif stripped.startswith("|"):
            table = [line]
            while i < len(lines) and lines[i].strip().startswith("|"):
                table.append(lines[i])
                i += 1
            if any(re.fullmatch(r"\|[-+:| ]+\|", row.strip()) and "+" in row for row in table):
                rows = [r for r in table if not re.fullmatch(r"\|[-+:| ]+\|", r.strip())]
                if rows:
                    columns = len(rows[0].strip().strip("|").split("|"))
                    out.extend([rows[0], "|" + "---|" * columns, *rows[1:]])
                else:
                    out.extend(fenced(table))
            else:
                out.extend(table)
        elif stripped.startswith("#+"):
            out.extend(fenced([line], "org"))
        else:
            out.append(inline(line))
    return out


def convert(data, template=False):
    lines = data.decode("utf-8-sig").splitlines()
    fields = []
    title = ""
    pos = 0
    placeholders = {"start-date": "{start}", "end-date": "{end}", "created": "{created}"}
    while pos < len(lines):
        field = re.fullmatch(r"#\+(title|start-date|end-date|case|created|category):\s*(.*)", lines[pos], re.I)
        if not field:
            break
        key, value = field[1].lower(), field[2]
        stamp = re.fullmatch(r"\[(\d{4}-\d{2}-\d{2}) [A-Za-z]{2,3}\]", value)
        if stamp:
            value = stamp[1]
        if template and key in placeholders and not value:
            value = placeholders[key]
        encoded = json.dumps(value, ensure_ascii=False)
        if key == "title":
            title = value
            if template and value == "<trip folder name>":
                title, encoded = "{title}", "{title-yaml}"
        fields.append(f"{key}: {encoded}")
        pos += 1
    header = ["---", *fields, "---", ""] if fields else []
    if title:
        header.extend(["# " + title, ""])
    rendered = body(lines[pos:], int(bool(title)))
    return ("\n".join(header + rendered).rstrip("\n") + "\n").encode()
