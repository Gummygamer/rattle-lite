# SPDX-License-Identifier: Apache-2.0
"""Shared concurrency policy for compilation and proof checking."""

def workers(ctx, requested):
    """Keep the normal count unless the lite profile is selected."""
    return min(requested, max(1, int(ctx.var.get("rattle_workers", "2")))) if ctx.var.get("rattle_lite") == "1" else requested
