from __future__ import annotations

from typing import Callable

from generator.families.lending_pool import build_lending_pool_bundle, list_lending_pool_variants
from generator.families.perp_margin import build_perp_margin_bundle, list_perp_margin_variants
from generator.families.rfq_settlement import build_rfq_settlement_bundle, list_rfq_settlement_variants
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
    "rfq_settlement": (list_rfq_settlement_variants, build_rfq_settlement_bundle),
    "perp_margin": (list_perp_margin_variants, build_perp_margin_bundle),
}

__all__ = ["FAMILY_REGISTRY"]
