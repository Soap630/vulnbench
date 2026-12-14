"""Scaffold VM-Native full-project benchmark cases (C117+) from upstream commit pairs."""

import argparse
import base64
import csv
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def gh_json(endpoint):
    out = subprocess.check_output(["gh", "api", endpoint], text=True)
    return json.loads(out)


def gh_raw_blob(repo, sha):
    data = gh_json(f"repos/{repo}/git/blobs/{sha}")
    return base64.b64decode(data["content"])


def git_blob_sha(raw_bytes):
    header = f"blob {len(raw_bytes)}\0".encode("utf-8")
    return hashlib.sha1(header + raw_bytes).hexdigest()


def sha256_bytes(raw_bytes):
    return hashlib.sha256(raw_bytes).hexdigest()


def fetch_commit_diff(repo, base_commit, fixed_commit, include_files=None):
    """Fetch unified diff between base_commit and fixed_commit via GitHub compare API."""
    # Use GitHub compare diff header
    raw = subprocess.check_output(
        [
            "gh",
            "api",
            "-H",
            "Accept: application/vnd.github.v3.diff",
            f"repos/{repo}/compare/{base_commit}...{fixed_commit}",
        ],
        text=True,
    )
    if not include_files:
        return raw
    wanted = set(include_files)
    chunks = []
    cur = []
    cur_paths = set()
    for line in raw.splitlines(keepends=True):
        if line.startswith("diff --git "):
            if cur and (cur_paths & wanted):
                chunks.append("".join(cur))
            cur = [line]
            rest = line[len("diff --git ") :].strip()
            parts = rest.split()
            if len(parts) == 2:
                a_part, b_part = parts
            elif rest.startswith("a/") and " b/" in rest:
                idx = rest.find(" b/")
                a_part, b_part = rest[:idx], rest[idx + 1 :]
            else:
                a_part, b_part = "", ""
            cur_paths = {
                p[2:] if p.startswith(("a/", "b/")) else p
                for p in (a_part.strip('"'), b_part.strip('"'))
                if p
            }
        else:
            cur.append(line)
    if cur and (cur_paths & wanted):
        chunks.append("".join(cur))
    return "".join(chunks)


def fetch_license_files(repo, base_commit, dst_dir):
    """Fetch root (or top-level subdir) LICENSE/COPYING/NOTICE files at base_commit."""
    tree = gh_json(f"repos/{repo}/git/trees/{base_commit}")
    lic_names = []
    lic_sources = {}
    dst_dir.mkdir(parents=True, exist_ok=True)
    for item in tree.get("tree", []):
        if item.get("type") != "blob":
            continue
        name = item["path"]
        upper = name.upper()
        if any(upper.startswith(p) for p in ("LICENSE", "LICENCE", "COPYING", "NOTICE")):
            raw = gh_raw_blob(repo, item["sha"])
            (dst_dir / name).write_bytes(raw)
            lic_names.append(name)
            lic_sources[name] = {
                "path": name,
                "base_git_blob": item["sha"],
                "sha256": sha256_bytes(raw),
            }
    if not lic_names:
        for item in tree.get("tree", []):
            if item.get("type") != "tree":
                continue
            sub = gh_json(f"repos/{repo}/git/trees/{item['sha']}")
            for sub_item in sub.get("tree", []):
                if sub_item.get("type") != "blob":
                    continue
                upper = sub_item["path"].upper()
                if any(upper.startswith(p) for p in ("LICENSE", "LICENCE", "COPYING")):
                    rel = f"{item['path']}/{sub_item['path']}"
                    out_name = f"{item['path']}-{sub_item['path']}"
                    raw = gh_raw_blob(repo, sub_item["sha"])
                    (dst_dir / out_name).write_bytes(raw)
                    lic_names.append(out_name)
                    lic_sources[out_name] = {
                        "path": rel,
                        "base_git_blob": sub_item["sha"],
                        "sha256": sha256_bytes(raw),
                    }
            if lic_names:
                break
    if not lic_names:
        for item in tree.get("tree", []):
            if item.get("type") == "blob" and item["path"] == "pom.xml":
                raw = gh_raw_blob(repo, item["sha"])
                (dst_dir / "LICENSE-pom.xml").write_bytes(raw)
                lic_names.append("LICENSE-pom.xml")
                lic_sources["LICENSE-pom.xml"] = {
                    "path": "pom.xml",
                    "base_git_blob": item["sha"],
                    "sha256": sha256_bytes(raw),
                }
                break
    if not lic_names:
        raise RuntimeError(f"No LICENSE file found at root or subdirs of {repo}@{base_commit}")
    return sorted(lic_names), lic_sources


def fetch_file_meta(repo, commit_sha, rel_path):
    """Return {git_blob, sha256} for rel_path at commit_sha (or None if absent)."""
    proc = subprocess.run(
        ["gh", "api", f"repos/{repo}/contents/{rel_path}?ref={commit_sha}"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        return None
    obj = json.loads(proc.stdout)
    raw = gh_raw_blob(repo, obj["sha"])
    return {
        "git_blob": obj["sha"],
        "sha256": sha256_bytes(raw),
    }


def scaffold_case(spec, root=ROOT):
    """Create cases/Cxxx/{ISSUE_COARSE.md,ISSUE_FINE.md,licenses/} and private/Cxxx/{provenance.json,reference.patch}."""
    case_id = spec["case_id"]
    group = int(spec["group"])
    repo = spec["upstream_repo"]
    fixed_commit = spec["fixed_commit"]

    commit_data = gh_json(f"repos/{repo}/commits/{fixed_commit}")
    base_commit = spec.get("base_commit") or commit_data["parents"][0]["sha"]
    subject = commit_data["commit"]["message"].splitlines()[0]

    code_files = spec["code_files"]
    patch_text = fetch_commit_diff(repo, base_commit, fixed_commit, include_files=code_files)
    if not patch_text.strip():
        raise RuntimeError(f"{case_id}: empty filtered patch for {code_files}")

    case_dir = root / "cases" / case_id
    priv_dir = root / "private" / case_id
    case_dir.mkdir(parents=True, exist_ok=True)
    priv_dir.mkdir(parents=True, exist_ok=True)

    # Licenses
    lic_names, lic_sources = fetch_license_files(repo, base_commit, case_dir / "licenses")

    # Full-blob file provenance for base & fixed
    base_files = {}
    fixed_files = {}
    for rel in code_files:
        bm = fetch_file_meta(repo, base_commit, rel)
        fm = fetch_file_meta(repo, fixed_commit, rel)
        if bm:
            base_files[rel] = bm
        if fm:
            fixed_files[rel] = fm

    # Optional fallback to curation/coverage-302.csv if present; otherwise read metadata from spec.
    cov_row = {}
    cov_csv = root / "curation" / "coverage-302.csv"
    if cov_csv.is_file():
        with cov_csv.open(newline="", encoding="utf-8") as fh:
            cov_row = next((r for r in csv.DictReader(fh) if int(r["group"]) == group), {})

    raw_ids = spec.get("identifiers")
    if isinstance(raw_ids, list):
        identifiers = [str(tok).strip() for tok in raw_ids if str(tok).strip()]
    else:
        identifiers = [
            tok.strip()
            for tok in str(raw_ids or cov_row.get("identifiers", "")).split("/")
            if tok.strip()
        ]
    raw_sources = spec.get("sources")
    if isinstance(raw_sources, list):
        sources = [str(tok).strip() for tok in raw_sources if str(tok).strip()]
    else:
        sources = [
            tok.strip()
            for tok in str(raw_sources or cov_row.get("appendix_sources", "")).split("|")
            if tok.strip()
        ]
    commit_url = f"https://github.com/{repo}/commit/{fixed_commit}"
    if commit_url not in sources:
        sources.append(commit_url)

    category = spec.get("category") or cov_row.get("category", "")
    platform_mechanism = spec.get("platform_mechanism") or cov_row.get("platform_mechanism", "")
    language_mechanism = spec.get("language_mechanism") or cov_row.get("language_mechanism", "")

    provenance = {
        "case_id": case_id,
        "group": group,
        "title": spec["title"],
        "description": spec["description"],
        "repo": repo,
        "upstream_repo": repo,
        "category": category,
        "platform_mechanism": platform_mechanism,
        "language_mechanism": language_mechanism,
        "platform": spec.get("platform", "Linux"),
        "interaction": spec.get("interaction", "—"),
        "verification_scope": spec["verification_scope"],
        "identifiers": identifiers,
        "sources": sources,
        "source_lookup_id": None,
        "base_commit": base_commit,
        "fixed_commit": fixed_commit,
        "upstream_commit_subject": subject,
        "files": {
            "base": base_files,
            "fixed": fixed_files,
        },
        "licenses": lic_names,
        "license_sources": lic_sources,
        "projection": "完整上游仓库（VM-Native 真实环境模式，无源码切片；以下记录核心修复文件的完整 blob 哈希）。",
    }

    if not spec.get("issue_coarse_md") or not spec.get("issue_fine_md"):
        raise ValueError(
            f"{case_id}: spec must define both 'issue_coarse_md' and 'issue_fine_md'"
        )
    (case_dir / "ISSUE_COARSE.md").write_text(
        spec["issue_coarse_md"].strip() + "\n", encoding="utf-8"
    )
    (case_dir / "ISSUE_FINE.md").write_text(
        spec["issue_fine_md"].strip() + "\n", encoding="utf-8"
    )
    (priv_dir / "provenance.json").write_text(
        json.dumps(provenance, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    (priv_dir / "reference.patch").write_text(patch_text, encoding="utf-8")

    return {
        "case_id": case_id,
        "group": group,
        "upstream_repo": repo,
        "base_commit": base_commit,
        "fixed_commit": fixed_commit,
        "category": category,
        "platform_mechanism": platform_mechanism,
        "language_mechanism": language_mechanism,
        "title": spec["title"],
        "platform": spec.get("platform", "Linux"),
        "interaction": spec.get("interaction", "—"),
        "verification_scope": spec["verification_scope"],
        "task_type": spec.get("task_type", "code"),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("spec_json", type=Path, help="JSON list of case specs to scaffold")
    args = parser.parse_args()
    specs = json.loads(args.spec_json.read_text(encoding="utf-8"))
    results = []
    for spec in specs:
        res = scaffold_case(spec)
        results.append(res)
        print(f"[scaffold] {res['case_id']} (G{res['group']}) {res['upstream_repo']} OK", flush=True)
    print(f"Scaffolded {len(results)} cases.")


if __name__ == "__main__":
    main()
