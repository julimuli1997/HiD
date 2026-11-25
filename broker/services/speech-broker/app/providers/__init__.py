"""Provider adapters: Azure cloud (production) and deterministic fakes (fixture)."""

from .registry import Providers, build_providers

__all__ = ["Providers", "build_providers"]
