#!/usr/bin/env python3
"""Release one container on the Connect Cloud platform through its REST API.

Settings come from the environment: CLOUD_API_URL, CLOUD_API_KEY, CONTAINER_ID,
IMAGE, ENV_REQUIRED and ENV_OPTIONAL (space-separated variable names). The
values of the listed names are read from the same environment and sent to the
container. Output shows only names, states, status codes and failure codes:
never a value, a key or a response body.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

REQUEST_TIMEOUT = 30
MAX_GET_RETRIES = 5
FAILED_STATES = ("failed", "stopped")
DEPLOYABLE_STATES = ("running", "stopped", "failed")
INFRA_NAMES = ("CLOUD_API_URL", "CLOUD_API_KEY", "CONTAINER_ID", "IMAGE")


class ReleaseError(Exception):
    """The release stops with exit code 1. The message is safe to print."""


class _Transient(Exception):
    """A GET that may be retried."""


class _Api:
    def __init__(self, base_url, key):
        self.base_url = base_url.rstrip("/")
        self.key = key

    def call(self, method, path, body=None):
        """Return (status, parsed JSON or None). Network errors raise OSError."""
        data = None if body is None else json.dumps(body).encode("utf-8")
        request = urllib.request.Request(self.base_url + path, data=data, method=method)
        request.add_header("Authorization", "Bearer " + self.key)
        request.add_header("Accept", "application/json")
        if data is not None:
            request.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(request, timeout=REQUEST_TIMEOUT) as response:
                status = response.status
                raw = response.read()
        except urllib.error.HTTPError as error:
            # The error body is never read: it may echo the request.
            return error.code, None
        if not raw:
            return status, None
        try:
            return status, json.loads(raw.decode("utf-8"))
        except ValueError:
            return status, None


class _Release:
    def __init__(self, api, container_id, image, interval, settle, time_limit):
        self.api = api
        self.container_path = "/api/v1/containers/" + container_id
        self.image = image
        self.interval = interval
        self.settle = settle
        self.time_limit = time_limit
        self.deadline = None
        self.get_failures = 0

    def _check_time(self):
        if time.monotonic() >= self.deadline:
            raise ReleaseError("time limit of {:g} seconds reached".format(self.time_limit))

    def _pause(self):
        self._check_time()
        time.sleep(self.interval)

    def _get_container(self):
        while True:
            self._check_time()
            try:
                status, body = self.api.call("GET", self.container_path)
                if status >= 500:
                    raise _Transient("HTTP {}".format(status))
                if not 200 <= status < 300 or not isinstance(body, dict) or not isinstance(body.get("state"), str):
                    raise ReleaseError("GET container failed: HTTP {}".format(status))
            except (_Transient, OSError) as error:
                self.get_failures += 1
                if self.get_failures > MAX_GET_RETRIES:
                    raise ReleaseError(
                        "GET container failed {} times in a row ({})".format(
                            self.get_failures, type(error).__name__ if isinstance(error, OSError) else error
                        )
                    )
                print("GET container failed ({}), retrying".format(
                    type(error).__name__ if isinstance(error, OSError) else error))
                self._pause()
                continue
            self.get_failures = 0
            return body

    def _post(self, action, body):
        try:
            status, _ = self.api.call("POST", self.container_path + "/" + action, body)
        except OSError as error:
            raise ReleaseError("POST {} failed ({}); not retried".format(action, type(error).__name__))
        if not 200 <= status < 300:
            raise ReleaseError("POST {} failed: HTTP {}; not retried".format(action, status))

    def run(self, variables):
        self.deadline = time.monotonic() + self.time_limit
        state = self._get_container()["state"]
        while state == "deploying":
            self._pause()
            state = self._get_container()["state"]
        if state not in DEPLOYABLE_STATES:
            raise ReleaseError("container state is {}; it cannot be deployed".format(state))

        self._post("env", {"set": variables})
        print("Sent {} variables".format(len(variables)))
        self._post("deploy", {"image": self.image})
        print("Deploy requested")
        self._watch()

    def _watch(self):
        seen_deploying = False
        running_since = None
        while True:
            self._check_time()
            body = self._get_container()
            state = body["state"]
            if state == "deploying":
                seen_deploying = True
                running_since = None
            elif state == "running":
                # A running state seen before this deploy started does not count.
                if seen_deploying:
                    return
                now = time.monotonic()
                if running_since is None:
                    running_since = now
                elif now - running_since >= self.settle:
                    return
            elif state in FAILED_STATES:
                raise ReleaseError("container state is {}, failureCode {}".format(
                    state, body.get("failureCode")))
            else:
                running_since = None
            time.sleep(self.interval)


def _check_api_url(url):
    parts = urllib.parse.urlsplit(url)
    if parts.scheme == "https" and parts.hostname:
        return
    if parts.scheme == "http" and parts.hostname == "127.0.0.1":
        return
    raise ReleaseError("CLOUD_API_URL must start with https://")


def release_from_env(environ, interval=5.0, settle=30.0, time_limit=900.0):
    """Release the container described by environ. Return the exit code."""
    try:
        required = environ.get("ENV_REQUIRED", "").split()
        optional = environ.get("ENV_OPTIONAL", "").split()
        missing = [name for name in INFRA_NAMES + tuple(required) if not environ.get(name)]
        if missing:
            raise ReleaseError("missing required settings: " + " ".join(missing))
        _check_api_url(environ["CLOUD_API_URL"])

        variables = {}
        for name in required:
            variables[name] = environ[name]
        for name in optional:
            if environ.get(name):
                variables[name] = environ[name]

        api = _Api(environ["CLOUD_API_URL"], environ["CLOUD_API_KEY"])
        _Release(api, environ["CONTAINER_ID"], environ["IMAGE"],
                 interval, settle, time_limit).run(variables)
    except ReleaseError as error:
        print("Release failed: {}".format(error))
        return 1
    print("Release succeeded: container is running the new image")
    return 0


def main():
    return release_from_env(os.environ)


if __name__ == "__main__":
    sys.exit(main())
