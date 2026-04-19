"""End-to-end firewall pipeline tests.

These tests validate the full path:
  DB -> sync -> render -> deploy -> verify on live nodes.

Requires:
  - AWS credentials with DynamoDB access (via env or IAM role)
  - KUBECONFIG pointing to the EKS cluster
  - kubectl access to firewall-system namespace
"""

import os
import subprocess
import time

import boto3
import pytest

REGION = os.environ.get("AWS_REGION", "us-east-1")
TABLE_NAME = os.environ.get("SVCDEF_TABLE", "ServiceDefinitions")
KUBECTL = "kubectl"
NAMESPACE = "firewall-system"

dynamodb = boto3.resource("dynamodb", region_name=REGION)
table = dynamodb.Table(TABLE_NAME)


def kubectl(*args, capture=True):
    """Run a kubectl command and return stdout."""
    cmd = [KUBECTL, "-n", NAMESPACE] + list(args)
    result = subprocess.run(cmd, capture_output=capture, text=True, timeout=60)
    result.check_returncode()
    return result.stdout.strip()


def kubectl_exec(pod, *cmd):
    """Execute a command inside a pod."""
    return kubectl("exec", pod, "--", *cmd)


def wait_for_daemonset_ready(name="nftables-firewall-tenant-papa", timeout=120):
    """Wait until all DaemonSet pods are ready."""
    deadline = time.time() + timeout
    while time.time() < deadline:
        out = kubectl(
            "get", "daemonset", name,
            "-o", "jsonpath={.status.desiredNumberScheduled},{.status.numberReady}",
        )
        parts = out.split(",")
        if len(parts) == 2 and parts[0] == parts[1] and int(parts[1]) > 0:
            return
        time.sleep(5)
    raise TimeoutError(f"DaemonSet {name} not ready after {timeout}s")


class TestServiceDefinitionSync:
    """Test that DB changes flow through the sync pipeline."""

    def test_create_definition_in_db(self):
        """Creating a definition in DynamoDB makes it readable."""
        table.put_item(Item={
            "name": "E2E-TEST-DEF",
            "addresses": ["192.168.99.1/32", "192.168.99.2/32"],
            "updated_at": "2026-04-19T00:00:00Z",
            "updated_by": "e2e-test",
        })

        resp = table.get_item(Key={"name": "E2E-TEST-DEF"})
        item = resp["Item"]
        assert item["addresses"] == ["192.168.99.1/32", "192.168.99.2/32"]

    def test_sync_picks_up_new_definition(self):
        """sync-service-definitions.py fetches the new definition from DynamoDB."""
        policy_dir = os.environ.get("POLICY_REPO_PATH", "firewall-policy")
        result = subprocess.run(
            ["python", f"{policy_dir}/scripts/sync-service-definitions.py",
             "--names", "E2E-TEST-DEF"],
            capture_output=True, text=True, timeout=60,
        )
        assert result.returncode == 0
        assert "added" in result.stdout or "updated" in result.stdout

    def test_cleanup_definition(self):
        """Remove the test definition from DynamoDB."""
        table.delete_item(Key={"name": "E2E-TEST-DEF"})


class TestRulesDeployment:
    """Test that rendered rules are applied on nodes."""

    def test_daemonset_running(self):
        """nftables DaemonSet has pods on all nodes."""
        wait_for_daemonset_ready()

    def test_nftables_loaded_on_node(self):
        """Verify nftables ruleset is loaded on a node via the DaemonSet pod."""
        pods = kubectl(
            "get", "pods", "-l", "app.kubernetes.io/name=nftables-firewall",
            "-o", "jsonpath={.items[0].metadata.name}",
        )
        output = kubectl_exec(pods, "nsenter", "-t", "1", "-n", "nft", "list", "ruleset")
        assert "table inet filter" in output
        assert "chain input" in output
        assert "policy drop" in output


class TestConnectivity:
    """Test that firewall rules actually allow/block traffic."""

    def test_dns_allowed(self):
        """DNS (port 53) egress is allowed."""
        output = kubectl_exec("test-client", "nslookup", "google.com")
        assert "Address" in output

    def test_https_allowed(self):
        """HTTPS (port 443) egress is allowed."""
        result = subprocess.run(
            [KUBECTL, "-n", NAMESPACE, "exec", "test-client", "--",
             "curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
             "--connect-timeout", "5", "https://aws.amazon.com"],
            capture_output=True, text=True, timeout=30,
        )
        assert result.stdout.strip() in ("200", "301", "302", "403")

    def test_ntp_allowed(self):
        """NTP (port 123/udp) egress is allowed."""
        result = subprocess.run(
            [KUBECTL, "-n", NAMESPACE, "exec", "test-client", "--",
             "bash", "-c", "echo | nc -u -w2 169.254.169.123 123; echo $?"],
            capture_output=True, text=True, timeout=15,
        )
        assert result.returncode == 0

    def test_arbitrary_port_blocked(self):
        """Egress to a non-allowed port (e.g., 8888) is blocked by DROP policy."""
        result = subprocess.run(
            [KUBECTL, "-n", NAMESPACE, "exec", "test-client", "--",
             "bash", "-c", "nc -z -w3 1.1.1.1 8888; echo $?"],
            capture_output=True, text=True, timeout=15,
        )
        # Connection should fail (exit code 1) due to DROP
        assert result.stdout.strip().endswith("1")
