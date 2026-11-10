# Registry build step (ADR-011 amendment "registry data is mounted, not baked"): the converter and validator
# scripts/registry-to-json.py as a runnable image. CODE ONLY: no registry file, no apiKey, no certificate is
# in any layer. The sources are mounted at /registry at run time (platforms/ from a secret store), the
# documents are written to mounted volumes; see docker/registry-build/build.sh for the contract.
FROM python:3.13-alpine

# Pinned for reproducibility; the converter needs a YAML parser and an X.509 parser.
RUN pip install --no-cache-dir pyyaml==6.0.2 cryptography==50.0.1

COPY scripts/registry-to-json.py /usr/local/bin/registry-to-json.py
COPY docker/registry-build/build.sh /usr/local/bin/registry-build
RUN chmod 0755 /usr/local/bin/registry-build /usr/local/bin/registry-to-json.py

ENTRYPOINT ["/usr/local/bin/registry-build"]
