from __future__ import annotations

from typing import Callable

from generator.families.lending_pool import build_lending_pool_bundle, list_lending_pool_variants
from generator.families.staking_escrow import build_staking_escrow_bundle, list_staking_escrow_variants
from generator.families.vault_yield import build_vault_yield_bundle, list_vault_yield_variants
from generator.spec import GeneratedTaskBundle, GeneratorVariant

FAMILY_REGISTRY: dict[
    str,
    tuple[Callable[[], list[GeneratorVariant]], Callable[[GeneratorVariant, str], GeneratedTaskBundle]],
] = {
    "vault_yield": (list_vault_yield_variants, build_vault_yield_bundle),
    "lending_pool": (list_lending_pool_variants, build_lending_pool_bundle),
    "staking_escrow": (list_staking_escrow_variants, build_staking_escrow_bundle),
}

__all__ = ["FAMILY_REGISTRY"]
