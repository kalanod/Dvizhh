enum ParticipationType {
  open('OPEN'),
  request('REQUEST'),
  friends('FRIENDS'),
  private('PRIVATE');

  const ParticipationType(this.id);
  final String id;

  bool get isAvailableInApp => this != private;

  static ParticipationType fromId(String id) => values.firstWhere(
    (type) => type.id == id,
    orElse: () => throw const FormatException('Неизвестный тип участия.'),
  );
}

typedef ParticipationOption = ({String name, String description});
