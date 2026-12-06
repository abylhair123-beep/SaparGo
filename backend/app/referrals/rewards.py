"""Начисление вознаграждения блогеру: только за реально оплаченную бронь.

Раньше вознаграждение начислялось в момент создания брони, ещё до оплаты,
поэтому брошенные и неоплаченные брони тоже приносили блогеру деньги.
Теперь при создании брони сумма только рассчитывается (booking.referral_reward),
а на баланс партнёра она попадает после подтверждённого платежа xPayment
и списывается обратно, если бронь отменили или вернули деньги.
"""
import logging

from app.bookings.models import Booking

logger = logging.getLogger("app")


def credit_referral_reward(booking: Booking) -> None:
    """Зачислить вознаграждение по оплаченной брони (идемпотентно)."""
    partner = booking.referral_partner
    if partner is None or booking.referral_credited:
        return
    reward = booking.referral_reward or 0
    partner.bookings_count = (partner.bookings_count or 0) + 1
    partner.total_earned = (partner.total_earned or 0) + reward
    partner.balance = (partner.balance or 0) + reward
    booking.referral_credited = True
    logger.info("[referral] бронь %s оплачена: партнёру %s начислено %s ₸", booking.id, partner.code, reward)


def revoke_referral_reward(booking: Booking) -> None:
    """Списать вознаграждение, если оплаченную бронь отменили или вернули (идемпотентно)."""
    partner = booking.referral_partner
    if partner is None or not booking.referral_credited:
        return
    reward = booking.referral_reward or 0
    partner.bookings_count = max(0, (partner.bookings_count or 0) - 1)
    partner.total_earned = max(0, (partner.total_earned or 0) - reward)
    partner.balance = max(0, (partner.balance or 0) - reward)
    booking.referral_credited = False
    logger.info("[referral] бронь %s отменена: у партнёра %s списано %s ₸", booking.id, partner.code, reward)
