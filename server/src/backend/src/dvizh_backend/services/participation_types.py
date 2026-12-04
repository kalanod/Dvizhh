from dvizh_backend.database.models.enums import EventParticipationType

PARTICIPATION_TYPES = {
    EventParticipationType.OPEN: (
        "Открытое",
        "Событие доступно всем. Можно присоединиться сразу, если есть места.",
    ),
    EventParticipationType.REQUEST: (
        "По заявке",
        "Событие доступно всем. Участие подтверждает организатор.",
    ),
    EventParticipationType.FRIENDS: (
        "Для друзей",
        "Участие доступно друзьям организатора. Они могут присоединиться сразу.",
    ),
    EventParticipationType.PRIVATE: (
        "Частное",
        "Событие доступно по прямой ссылке в вебе.",
    ),
}
