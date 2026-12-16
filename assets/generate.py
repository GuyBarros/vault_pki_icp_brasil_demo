"""Generate the architecture diagrams in this directory. Run: python3 assets/generate.py"""
import sys
from pathlib import Path
from xml.sax.saxutils import escape

W, H = 1100, 660
FONT = "-apple-system, 'Segoe UI', Helvetica, Arial, sans-serif"
STYLES = {
    "vault": ("#1b1714", "#1b1714", "#f4efe6"),
    "chip": ("#2e2924", "#5a524a", "#f4efe6"),
    "pki": ("#dae8fc", "#6c8ebf", "#1b1714"),
    "kv": ("#d5e8d4", "#82b366", "#1b1714"),
    "db": ("#ffe6cc", "#d79b00", "#1b1714"),
    "auth": ("#e1d5e7", "#9673a6", "#1b1714"),
    "node": ("#ffffff", "#666666", "#1b1714"),
    "files": ("#fff2cc", "#d6b656", "#1b1714"),
    "ext": ("#f5f5f5", "#999999", "#1b1714"),
}


class Svg:
    def __init__(self, title, subtitle):
        self.parts = [
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="{FONT}">',
            "<defs><marker id='a' viewBox='0 0 10 10' refX='9' refY='5' markerWidth='7' markerHeight='7' orient='auto-start-reverse'>"
            "<path d='M0,0 L10,5 L0,10 z' fill='#444'/></marker></defs>",
            f'<rect width="{W}" height="{H}" fill="#ffffff"/>',
            f'<text x="20" y="32" font-size="19" font-weight="700" fill="#1b1714">{escape(title)}</text>',
            f'<text x="20" y="54" font-size="13" fill="#555">{escape(subtitle)}</text>',
        ]
        self.labels = []

    def group(self, x, y, w, h, label, fill="#fbfaf8", bottom=False):
        ty = y + h - 10 if bottom else y + 20
        self.parts.append(
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{fill}" stroke="#8a8a8a" stroke-dasharray="6 4"/>'
            f'<text x="{x + 12}" y="{ty}" font-size="12.5" font-weight="600" fill="#555">{escape(label)}</text>'
        )

    def box(self, x, y, w, h, title, lines=(), style="node", size=13):
        fill, stroke, color = STYLES[style]
        self.parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{fill}" stroke="{stroke}" stroke-width="1.4"/>')
        n = 1 + len(lines)
        line_h = 15
        top = y + h / 2 - (n - 1) * line_h / 2 + 4
        self.parts.append(
            f'<text x="{x + w / 2}" y="{top}" text-anchor="middle" font-size="{size}" font-weight="700" fill="{color}">{escape(title)}</text>'
        )
        for i, line in enumerate(lines, 1):
            self.parts.append(
                f'<text x="{x + w / 2}" y="{top + i * line_h}" text-anchor="middle" font-size="11.5" fill="{color}">{escape(line)}</text>'
            )

    def arrow(self, pts, label=None, at=None, both=False):
        d = " ".join(f"{x},{y}" for x, y in pts)
        start = " marker-start='url(#a)'" if both else ""
        self.parts.append(f"<polyline points='{d}' fill='none' stroke='#444' stroke-width='1.5' marker-end='url(#a)'{start}/>")
        if label:
            if at is None:
                (x1, y1), (x2, y2) = pts[0], pts[1]
                at = ((x1 + x2) / 2, (y1 + y2) / 2)
            self.labels.append((at, label))

    def save(self, path):
        for (x, y), label in self.labels:
            rows = label.split("\n")
            w = max(len(r) for r in rows) * 6.3 + 10
            h = 15 * len(rows) + 4
            self.parts.append(f'<rect x="{x - w / 2}" y="{y - h / 2}" width="{w}" height="{h}" rx="3" fill="#ffffff" fill-opacity="0.95"/>')
            for i, r in enumerate(rows):
                yy = y - h / 2 + 14 + i * 15
                self.parts.append(f'<text x="{x}" y="{yy}" text-anchor="middle" font-size="11" fill="#333">{escape(r)}</text>')
        self.parts.append("</svg>")
        Path(path).write_text("\n".join(self.parts) + "\n")


# Shared geometry. Left column 20-220, runtime group 250-900, right column 930-1080.
VAULT = (280, 100, 590, 190)   # x, y, w, h
ROW2_Y, ROW2_H = 360, 100
ROW3_Y, ROW3_H = 530, 80
RENDER = (280, 200)            # x, w
FILES = (510, 140)
APP = (730, 160)
DB = (580, 200)
LEFT = (20, 200)


def vault(s, title, sub, auth_title, auth_lines):
    x, y, w, h = VAULT
    s.box(x, y, w, h, "", style="vault")
    s.parts.append(f'<text x="{x + 16}" y="{y + 26}" font-size="14" font-weight="700" fill="#f4efe6">{escape(title)}</text>')
    s.parts.append(f'<text x="{x + 16}" y="{y + 46}" font-size="11.5" fill="#cfc6b8">{escape(sub)}</text>')
    s.parts.append(f'<text x="{x + 16}" y="{y + 76}" font-size="12" font-weight="600" fill="#f4efe6">namespace demo</text>')
    cy, ch, cw = y + 88, 86, 134
    chips = [
        (auth_title, auth_lines, "auth"),
        ("pki_root → pki_int", ["role demo-server", "service TLS, TTL 1 min"], "pki"),
        ("kv/icp-brasil", ["ICP-Brasil A1 cert + keys", "stored, not issued"], "kv"),
        ("database", ["role demo-app", "PostgreSQL, TTL 2 min"], "db"),
    ]
    for i, (t, lines, st) in enumerate(chips):
        s.box(x + 14 + i * (cw + 10), cy, cw, ch, t, lines, st, size=12)


def common(s, renderer, files, app, db, browser_label, render_label):
    vx, vy, vw, vh = VAULT
    rx, rw = RENDER
    fx, fw = FILES
    ax, aw = APP
    dx, dw = DB
    s.box(rx, ROW2_Y, rw, ROW2_H, renderer[0], renderer[1])
    s.box(fx, ROW2_Y, fw, ROW2_H, files[0], files[1], "files")
    s.box(ax, ROW2_Y, aw, ROW2_H, app[0], app[1])
    s.box(dx, ROW3_Y, dw, ROW3_H, db[0], db[1], "db")
    s.box(930, ROW2_Y + 10, 150, 80, "Browser", ["three cards:", "ICP-Brasil, PKI, DB"], "ext")

    # renderer -> Vault
    s.arrow([(rx + rw / 2, ROW2_Y), (rx + rw / 2, vy + vh)], render_label, at=(rx + rw / 2, (ROW2_Y + vy + vh) / 2))
    # renderer -> files -> app
    s.arrow([(rx + rw, ROW2_Y + 50), (fx, ROW2_Y + 50)])
    s.labels.append(((rx + rw + (fx - rx - rw) / 2, ROW2_Y + 35), "writes"))
    s.arrow([(fx + fw, ROW2_Y + 50), (ax, ROW2_Y + 50)])
    s.labels.append(((fx + fw + 20, ROW2_Y + 35), "reads"))
    # Vault -> PostgreSQL (creates roles), in the gap between files and app
    gx = (fx + fw + ax) / 2
    s.arrow([(gx, vy + vh), (gx, ROW3_Y)], "creates and\nrevokes roles", at=(gx, ROW2_Y - 32))
    # app -> PostgreSQL
    s.arrow([(ax + aw - 40, ROW2_Y + ROW2_H), (ax + aw - 40, ROW3_Y + 40), (dx + dw, ROW3_Y + 40)],
            "SQL as the\ndynamic role", at=(ax + aw - 40, ROW3_Y + 2))
    # browser -> app
    s.arrow([(930, ROW2_Y + 50), (ax + aw, ROW2_Y + 50)], browser_label, at=(915, ROW2_Y + 112))


def terraform(s, lines, y=110, h=90, title="Terraform  terraform/"):
    s.box(LEFT[0], y, LEFT[1], h, title, lines, "ext")
    s.arrow([(LEFT[0] + LEFT[1], y + h / 2), (VAULT[0], y + h / 2)], "configures", at=(250, y + h / 2 - 14))


def podman(out):
    s = Svg("Podman lab", "scripts/podman-lab.sh · Compose project vault-pki-demo · secrets rendered by Vault Agent")
    s.group(250, 70, 650, 570, "Compose project vault-pki-demo (Podman or Docker)")
    vault(s, "vault container · hashicorp/vault-enterprise:2.2-ent",
          "dev mode, in memory, root token root · :8200 · needs VAULT_LICENSE (or bring your own: VAULT_ADDR)",
          "auth/approle", ["role demo-app", "policy demo-app"])
    common(s,
           ("vault-agent container", ["vault-enterprise:2.2-ent", "AppRole login", "templates → JSON"]),
           ("volume", ["rendered-secrets", "db.json · tls.json", "icp.json"]),
           ("app container", ["Python UI", ":8080 HTTP", ":8443 HTTPS"]),
           ("postgres container", ["postgres:16-alpine · :5432", "table registros"]),
           "HTTP :8080\nHTTPS :8443", "AppRole login,\nread and renew")
    terraform(s, ["mounts, roles, policies,", "AppRole, KV secret"])
    s.box(LEFT[0], ROW2_Y, LEFT[1], ROW2_H, "deploy/podman/secrets/", ["role_id · secret_id", "agent-vault.hcl", "written by the lab script"], "ext")
    s.arrow([(LEFT[0] + LEFT[1], ROW2_Y + 50), (RENDER[0], ROW2_Y + 50)], "mounted", at=(250, ROW2_Y + 36))
    s.save(out)


def nomad(out):
    s = Svg("Nomad lab", "scripts/nomad-lab.sh · jobs vault-pki-demo and vault-pki-demo-db · secrets rendered by Nomad templates")
    s.group(250, 300, 650, 340, "Nomad client (host network, docker or podman driver)", bottom=True)
    vault(s, "Your Vault Enterprise · VAULT_ADDR",
          "already running; this lab does not start one · Enterprise or HCP Vault (namespaces)",
          "Nomad Vault token", ["child token,", "policy demo-app"])
    common(s,
           ("Nomad template stanzas", ["vault { policies = demo-app", "namespace = demo }", "change_mode = noop"]),
           ("task secrets dir", ["secrets/ in the task", "db.json · tls.json", "icp.json"]),
           ("job vault-pki-demo", ["task demo", "vault-pki-icp-brasil-demo:local", ":8080 · :8443"]),
           ("job vault-pki-demo-db", ["PostgreSQL · 127.0.0.1:5432", "table registros"]),
           "HTTP :8080\nHTTPS :8443", "read and renew\n(Nomad-derived token)")
    terraform(s, ["mounts, roles,", "policy demo-app, KV secret"])
    s.box(LEFT[0], ROW2_Y, LEFT[1], ROW2_H, "Nomad agent vault stanza", ["token that can create", "child tokens with", "policy demo-app"], "ext")
    s.arrow([(LEFT[0] + LEFT[1], ROW2_Y + 50), (RENDER[0], ROW2_Y + 50)], "derives", at=(250, ROW2_Y + 36))
    s.save(out)


def kubernetes(out):
    s = Svg("Kubernetes lab", "scripts/kubernetes-lab.sh · kind, minikube, or any cluster · secrets synced by the Vault Secrets Operator")
    s.group(250, 300, 650, 340, "Kubernetes cluster", bottom=True)
    s.group(500, 330, 390, 300, "namespace vault-demo", fill="#f3f6fa")
    vault(s, "Your Vault Enterprise · VAULT_ADDR",
          "already running, in this cluster or outside it · Enterprise or HCP Vault (namespaces)",
          "auth/kubernetes", ["role demo-app", "audience vault"])
    common(s,
           ("Vault Secrets Operator", ["VaultConnection · VaultAuth", "VaultDynamicSecret", "VaultPKISecret · VaultStaticSecret"]),
           ("Kubernetes Secrets", ["db-creds · service-tls", "icp-brasil", "→ /vault/secrets"]),
           ("demo-app Deployment", ["ServiceAccount demo-app", "Service NodePort", "8085 → node port 30085"]),
           ("postgres Deployment", ["Service postgres :5432", "table registros"]),
           "127.0.0.1:8085\n(node port 30085)", "Kubernetes login,\nread and renew")
    terraform(s, ["also enables auth/kubernetes", "(enable_kubernetes_auth)"])
    s.box(LEFT[0], ROW2_Y, LEFT[1], ROW2_H, "ServiceAccount vault-auth", ["system:auth-delegator", "Vault uses its token", "to call TokenReview"], "ext")
    s.arrow([(LEFT[0] + LEFT[1], ROW2_Y + 50), (RENDER[0], ROW2_Y + 50)], "validates SA\ntokens", at=(250, ROW2_Y + 80))
    s.save(out)


def eks(out):
    s = Svg("Amazon EKS lab", "EKS/eks-lab.sh · Vault Enterprise in the cluster · RDS for PostgreSQL · secrets synced by the Vault Secrets Operator")
    s.group(250, 70, 650, 570, "AWS region · VPC 10.0.0.0/16 · EKS managed nodes in private subnets")
    vault(s, "Vault Enterprise 2.2.2 · Helm, namespace vault",
          "vault-0..2 · Raft on EBS gp3 · AWS KMS auto-unseal via IRSA · TLS listener",
          "auth/kubernetes", ["role demo-app", "audience vault"])
    common(s,
           ("Vault Secrets Operator", ["VaultConnection · VaultAuth", "VaultDynamicSecret", "VaultPKISecret · VaultStaticSecret"]),
           ("Kubernetes Secrets", ["db-creds · service-tls", "icp-brasil", "→ /vault/secrets"]),
           ("demo-app Deployment", ["namespace vault-demo", "image from ECR", "Service LoadBalancer"]),
           ("RDS for PostgreSQL 17", ["database subnets, TLS required", "master user vault · table registros"]),
           "Classic LB\n:8085 · :8443\nAPP_ALLOWED_CIDRS", "Kubernetes login,\nread and renew")
    terraform(s, ["EKS/terraform: VPC, EKS, RDS,", "ECR, KMS, Vault, VSO", "then terraform/ via", "port-forward :18200"], y=90, h=100, title="Terraform")
    s.box(LEFT[0], 210, LEFT[1], 70, "AWS KMS key", ["auto-unseal"], "ext")
    s.arrow([(LEFT[0] + LEFT[1], 245), (VAULT[0], 245)], "unseal", at=(250, 231), both=True)
    s.box(LEFT[0], ROW2_Y, LEFT[1], ROW2_H, "ServiceAccount vault-auth", ["system:auth-delegator", "long-lived token Secret", "for TokenReview"], "ext")
    s.arrow([(LEFT[0] + LEFT[1], ROW2_Y + 50), (RENDER[0], ROW2_Y + 50)], "validates SA\ntokens", at=(250, ROW2_Y + 80))
    s.box(LEFT[0], ROW3_Y, LEFT[1], ROW3_H, "Amazon ECR", ["<cluster>/demo-app", "pushed by eks-lab.sh"], "ext")
    s.arrow([(LEFT[0] + LEFT[1] / 2, ROW3_Y + ROW3_H), (LEFT[0] + LEFT[1] / 2, 628), (805, 628), (805, ROW2_Y + ROW2_H)],
            "image pull", at=(450, 628))
    s.save(out)


if __name__ == "__main__":
    d = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent
    d.mkdir(exist_ok=True)
    podman(d / "architecture-podman.svg")
    nomad(d / "architecture-nomad.svg")
    kubernetes(d / "architecture-kubernetes.svg")
    eks(d / "architecture-eks.svg")
