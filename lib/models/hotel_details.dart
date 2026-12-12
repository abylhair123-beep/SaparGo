/// Структурированная информация об отеле для карточки тура.
///
/// Заполняется турагентством в кабинете, а если данных нет — бэкенд
/// может дополнить их из контент-API отелей (enrichment). Фронт просто
/// рендерит то, что пришло: пустые секции не показываются.
class HotelVenue {
  const HotelVenue({
    required this.name,
    this.type,
    this.description,
    this.photos = const [],
  });

  final String name;
  final String? type; // «Основной», «À la carte», «Лобби-бар», ...
  final String? description;
  final List<String> photos;

  factory HotelVenue.fromJson(Map<String, dynamic> json) {
    return HotelVenue(
      name: json['name'] as String? ?? '',
      type: json['type'] as String?,
      description: json['description'] as String?,
      photos: HotelDetails._stringList(json['photos']),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        if (type != null) 'type': type,
        if (description != null) 'description': description,
        'photos': photos,
      };
}

class HotelDetails {
  const HotelDetails({
    this.openedYear,
    this.renovatedYear,
    this.buildings,
    this.floors,
    this.rooms,
    this.airportDistanceKm,
    this.locationNote,
    this.beachType,
    this.beachLine,
    this.beachDistanceM,
    this.beachEntry,
    this.beachAmenities = const [],
    this.beachDescription,
    this.beachPhotos = const [],
    this.poolsCount,
    this.aquaparksCount,
    this.poolsDescription,
    this.poolsPhotos = const [],
    this.entertainment = const [],
    this.sport = const [],
    this.entertainmentDescription,
    this.entertainmentPhotos = const [],
    this.restaurants = const [],
    this.bars = const [],
    this.mealTypeFull,
    this.alcohol,
    this.diningDescription,
    this.kids = const [],
    this.kidsDescription,
    this.kidsPhotos = const [],
  });

  // Когда открыт / реновация / структура отеля
  final int? openedYear;
  final int? renovatedYear;
  final int? buildings; // число корпусов
  final int? floors; // этажность
  final int? rooms; // число номеров
  final int? airportDistanceKm; // расстояние до аэропорта, км
  final String? locationNote; // краткое расположение (город/район)

  // Пляж
  final String? beachType; // «Песчаный», «Галечный», ...
  final int? beachLine; // линия пляжа (1 — первая)
  final int? beachDistanceM; // расстояние до пляжа, м
  final String? beachEntry; // вход в воду: «Песок», «Галька», «Понтон»
  final List<String> beachAmenities; // зонтики, шезлонги, полотенца...
  final String? beachDescription;
  final List<String> beachPhotos;

  // Бассейны и аквапарки
  final int? poolsCount;
  final int? aquaparksCount;
  final String? poolsDescription;
  final List<String> poolsPhotos;

  // Развлечения и спорт
  final List<String> entertainment;
  final List<String> sport;
  final String? entertainmentDescription;
  final List<String> entertainmentPhotos;

  // Рестораны и бары
  final List<HotelVenue> restaurants;
  final List<HotelVenue> bars;
  final String? mealTypeFull; // «Ультра всё включено», ...
  final String? alcohol; // «Местный и импортный», «Местный», ...
  final String? diningDescription;

  // Для детей (всегда показываем последним, если есть)
  final List<String> kids;
  final String? kidsDescription;
  final List<String> kidsPhotos;

  bool get hasBeach =>
      (beachType != null && beachType!.isNotEmpty) || beachLine != null || beachPhotos.isNotEmpty;
  bool get hasPools => poolsCount != null || aquaparksCount != null || poolsPhotos.isNotEmpty;
  bool get hasEntertainment =>
      entertainment.isNotEmpty || sport.isNotEmpty || entertainmentPhotos.isNotEmpty;
  bool get hasDining => restaurants.isNotEmpty || bars.isNotEmpty;
  bool get hasKids => kids.isNotEmpty || kidsPhotos.isNotEmpty;
  bool get hasOpening =>
      openedYear != null ||
      renovatedYear != null ||
      buildings != null ||
      floors != null ||
      rooms != null ||
      airportDistanceKm != null ||
      (locationNote != null && locationNote!.isNotEmpty);

  bool get isEmpty =>
      !hasOpening && !hasBeach && !hasPools && !hasEntertainment && !hasDining && !hasKids;
  bool get isNotEmpty => !isEmpty;

  static List<String> _stringList(dynamic value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    return const [];
  }

  static List<HotelVenue> _venues(dynamic value) {
    if (value is List) {
      return value
          .whereType<Map>()
          .map((e) => HotelVenue.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return const [];
  }

  static int? _int(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// Пустой объект, если на входе null/не-Map.
  factory HotelDetails.fromJson(dynamic raw) {
    if (raw is! Map) return const HotelDetails();
    final json = Map<String, dynamic>.from(raw);
    return HotelDetails(
      openedYear: _int(json['openedYear'] ?? json['opened_year']),
      renovatedYear: _int(json['renovatedYear'] ?? json['renovated_year']),
      buildings: _int(json['buildings']),
      floors: _int(json['floors']),
      rooms: _int(json['rooms']),
      airportDistanceKm: _int(json['airportDistanceKm'] ?? json['airport_distance_km']),
      locationNote: json['locationNote'] as String? ?? json['location_note'] as String?,
      beachType: json['beachType'] as String? ?? json['beach_type'] as String?,
      beachLine: _int(json['beachLine'] ?? json['beach_line']),
      beachDistanceM: _int(json['beachDistanceM'] ?? json['beach_distance_m']),
      beachEntry: json['beachEntry'] as String? ?? json['beach_entry'] as String?,
      beachAmenities: _stringList(json['beachAmenities'] ?? json['beach_amenities']),
      beachDescription: json['beachDescription'] as String? ?? json['beach_description'] as String?,
      beachPhotos: _stringList(json['beachPhotos'] ?? json['beach_photos']),
      poolsCount: _int(json['poolsCount'] ?? json['pools_count']),
      aquaparksCount: _int(json['aquaparksCount'] ?? json['aquaparks_count']),
      poolsDescription: json['poolsDescription'] as String? ?? json['pools_description'] as String?,
      poolsPhotos: _stringList(json['poolsPhotos'] ?? json['pools_photos']),
      entertainment: _stringList(json['entertainment']),
      sport: _stringList(json['sport']),
      entertainmentDescription:
          json['entertainmentDescription'] as String? ?? json['entertainment_description'] as String?,
      entertainmentPhotos: _stringList(json['entertainmentPhotos'] ?? json['entertainment_photos']),
      restaurants: _venues(json['restaurants']),
      bars: _venues(json['bars']),
      mealTypeFull: json['mealTypeFull'] as String? ?? json['meal_type_full'] as String?,
      alcohol: json['alcohol'] as String?,
      diningDescription: json['diningDescription'] as String? ?? json['dining_description'] as String?,
      kids: _stringList(json['kids']),
      kidsDescription: json['kidsDescription'] as String? ?? json['kids_description'] as String?,
      kidsPhotos: _stringList(json['kidsPhotos'] ?? json['kids_photos']),
    );
  }

  Map<String, dynamic> toJson() => {
        if (openedYear != null) 'openedYear': openedYear,
        if (renovatedYear != null) 'renovatedYear': renovatedYear,
        if (buildings != null) 'buildings': buildings,
        if (floors != null) 'floors': floors,
        if (rooms != null) 'rooms': rooms,
        if (airportDistanceKm != null) 'airportDistanceKm': airportDistanceKm,
        if (locationNote != null) 'locationNote': locationNote,
        if (beachType != null) 'beachType': beachType,
        if (beachLine != null) 'beachLine': beachLine,
        if (beachDistanceM != null) 'beachDistanceM': beachDistanceM,
        if (beachEntry != null) 'beachEntry': beachEntry,
        'beachAmenities': beachAmenities,
        if (beachDescription != null) 'beachDescription': beachDescription,
        'beachPhotos': beachPhotos,
        if (poolsCount != null) 'poolsCount': poolsCount,
        if (aquaparksCount != null) 'aquaparksCount': aquaparksCount,
        if (poolsDescription != null) 'poolsDescription': poolsDescription,
        'poolsPhotos': poolsPhotos,
        'entertainment': entertainment,
        'sport': sport,
        if (entertainmentDescription != null) 'entertainmentDescription': entertainmentDescription,
        'entertainmentPhotos': entertainmentPhotos,
        'restaurants': restaurants.map((v) => v.toJson()).toList(),
        'bars': bars.map((v) => v.toJson()).toList(),
        if (mealTypeFull != null) 'mealTypeFull': mealTypeFull,
        if (alcohol != null) 'alcohol': alcohol,
        if (diningDescription != null) 'diningDescription': diningDescription,
        'kids': kids,
        if (kidsDescription != null) 'kidsDescription': kidsDescription,
        'kidsPhotos': kidsPhotos,
      };
}
