"""One schematic network in local survey metres, shared by every zoom level."""


def add_overview(asset):
    runs = {run["name"]: run for run in asset["runs"]}
    lifts = {lift["name"]: lift for lift in asset["lifts"]}

    def guide(feature, rank, *paths, label_at=None):
        feature["guide"] = {
            "rank": rank,
            "paths": [[list(point) for point in path] for path in paths],
        }
        # Pin the label to a knot or part of the curve between two knots.
        # For example, 1.5 is halfway from the second knot to the third.
        if label_at is not None:
            assert 0 < label_at < len(paths[0]) - 1
            feature["guide"]["labelAt"] = label_at

    def lift(name, lift_type, base=None, top=None, rank="main", label_at=None):
        feature = lifts[name]
        line = feature["lines"][0]
        ends = base or line[0], top or line[-1]
        guide(feature, rank, ends, label_at=label_at)
        feature["guide"]["liftType"] = lift_type
        return ends

    def piste(name, *knots, rank="main", label_at=None):
        guide(runs[name], rank, knots, label_at=label_at)

    # Share a single knot at each interchange. Paired lifts and short practice
    # lifts have their own identities in the directory, even when drawn together.
    town, central = lift("Hochzillertal III", "gondola", label_at=0.64)
    snow, oefeler = lift("8er Schnee-Express", "chair")
    marend, wimbach = lift("Wimbachexpress", "gondola", label_at=0.35)
    neuhuette, neuhuetten = lift("Neuhüttenbahn", "chair", label_at=0.65)
    topjet, sonnen = lift("Topjet", "chair")
    sonnen_base, _ = lift("Sonnenjet", "chair", top=sonnen, label_at=0.29)
    _, wedel = lift("4er Wedelexpress", "chair", base=topjet)
    hochfuegen, _ = lift("Zillertal Shuttle", "gondola", top=wedel, label_at=0.39)
    _, jet = lift("8er Jet", "gondola", base=hochfuegen, label_at=0.31)
    waid, summit = lift("Waidoffen", "chair")
    _, middle = lift("Hochzillertal I", "gondola", base=town, rank="twin", label_at=0.68)
    lift("Hochzillertal II", "gondola", base=middle, top=central, rank="twin")

    # Kaltenbach valley and the Neuhütten fan. Keep the Goldpiste continuous
    # past the middle station.
    piste(
        "Stephan Eberharter Goldpiste",
        neuhuette,
        (-2300, 690),
        (-2610, 1000),
        (-2830, 1160),
        (-3130, 1530),
        (-3240, 1990),
        (-3500, 2280),
        (-3890, 2370),
        town,
        label_at=5.83,
    )
    olympia = (-920, -10)
    neuhut_fork = (-1120, 60)
    olympia_merge = (-1280, 265)
    neuhut_merge = (-1540, 230)
    piste(
        "6er Neuhütten",
        neuhuetten,
        olympia,
        neuhut_fork,
        olympia_merge,
        neuhut_merge,
        (-1740, 480),
        neuhuette,
        label_at=4.5,
    )
    piste("Neuhütte", neuhut_fork, (-1340, 30), neuhut_merge, rank="regular")
    piste("Stephan Eberharter Olympiaabfahrt", olympia, (-970, 210), olympia_merge, rank="variant")
    piste(
        "Neuhüttenbahn leicht",
        neuhut_merge,
        (-1980, 215),
        (-2080, 420),
        neuhuette,
        rank="variant",
        label_at=1.1,
    )

    # Runs from Sonnenjet and Wimbach into the central lift stations.
    upper_crossing = (-1980, -1720)
    mizun_crossing = (-1790, -780)
    central_fork = (-2180, -95)
    piste(
        "Zentralstation",
        upper_crossing,
        (-1980, -1300),
        mizun_crossing,
        (-2090, -385),
        central_fork,
        central,
        neuhuette,
        label_at=2.55,
    )
    piste(
        "Anfängerlifte bei Marendalm",
        central,
        (-2540, -80),
        sonnen_base,
        marend,
        snow,
        label_at=0.9,
    )
    _, mizun = lift("6er Mizunbahn", "chair", base=marend, rank="regular")
    zirben = (-1960, -510)
    piste(
        "Sonnenjet über Neuhütten",
        sonnen,
        (-915, -215),
        (-1320, -185),
        (-1660, -270),
        central_fork,
        rank="regular",
        label_at=1.15,
    )
    piste(
        "Sonnenjet zur Marendalm",
        sonnen,
        mizun,
        (-1540, -485),
        zirben,
        (-2370, -280),
        sonnen_base,
        label_at=1.65,
    )
    piste("Zirbenlift leicht", zirben, (-2310, -570), sonnen_base, rank="variant")
    park = (-1230, -1390)
    mizun_fork = (-1510, -1270)
    kross_fork = (-1870, -1060)
    piste("Krössbichl", wimbach, park, mizun_fork, kross_fork, (-2280, -970), marend, label_at=1.47)
    piste(
        "Mizunbahn leicht",
        mizun,
        (-1410, -745),
        mizun_crossing,
        (-2220, -705),
        marend,
        rank="variant",
        label_at=2.9,
    )
    piste("Mizunbahn schwer", mizun_fork, (-1530, -980), mizun_crossing, rank="variant")

    # Öfeler, Panorama and the second valley descent to Aschau.
    traverse = (-2420, -1510)
    kross_top = (-1670, -1440)
    piste(
        "Krössbichl leicht", park, kross_top, (-2110, -1420), traverse, rank="regular", label_at=1.4
    )
    piste("Krössbichl mittel", kross_top, (-1820, -1290), kross_fork, rank="variant")
    piste(
        "Krössbichl zum Schnee Express",
        kross_fork,
        (-2280, -1150),
        (-2630, -985),
        snow,
        rank="regular",
        label_at=1.35,
    )
    piste("Öfelerbahn", oefeler, upper_crossing, traverse, label_at=0.65)
    piste("Schnee Express über Öfeler", oefeler, (-1930, -1550), traverse, rank="variant")
    aschau_fork = (-3027, -997)
    piste("Schnee Express", traverse, (-2700, -1350), aschau_fork, snow, label_at=1.35)
    panorama_base, panorama = lift("Panoramalift", "surface", base=traverse, rank="regular")
    kristall, _ = lift("8er Kristall-Express", "chair", top=panorama, rank="regular")
    piste(
        "Panoramalift",
        panorama,
        (-2260, -1910),
        (-2590, -1680),
        kristall,
        rank="regular",
        label_at=1.2,
    )
    piste("Panoramalift · Rennstrecke", panorama, (-2020, -1810), panorama_base, rank="regular")
    piste(
        "Skiroute Schneeexpress",
        kristall,
        (-3210, -1650),
        (-3210, -1290),
        snow,
        rank="variant",
        label_at=1.9,
    )
    hirsch_base, hirsch = lift("Hirschbichllift", "surface", top=park, rank="local")
    piste("Funnyslope", hirsch, (-1140, -1600), hirsch_base, rank="regular", label_at=1.2)
    piste("Funpark", oefeler, kross_top, kross_fork, rank="regular", label_at=1.35)
    aschau_merge = (-3710, -550)
    piste(
        "Talabfahrt Aschau",
        aschau_fork,
        aschau_merge,
        (-4440, -440),
        runs["Talabfahrt Aschau"]["lines"][0][-1],
        label_at=1.7,
    )
    piste(
        "Skiroute Aschau",
        aschau_fork,
        (-3510, -1340),
        (-3890, -1750),
        (-3720, -940),
        aschau_merge,
        rank="variant",
        label_at=1.6,
    )

    # The pass between the two areas has a lift up each side.
    topjet_merge = (-335, -280)
    piste("Topjet", sonnen, (-525, -320), topjet_merge, topjet)
    piste("Topjet schwarz", sonnen, (-375, -575), topjet_merge, rank="variant")
    wedel_fork, wedel_merge = (340, -1280), (150, -780)
    piste("Wedelexpress", wedel, wedel_fork, (90, -1100), wedel_merge, topjet, label_at=2.0)
    piste("Wedelexpress schwarz", wedel_fork, (320, -965), wedel_merge, rank="variant")
    piste("Hochalmabfahrt", topjet, (175, -60), (60, 510), (-222, 908), rank="regular")

    # Hochfügen's numbering starts over. Holzalm and the shuttle share a
    # section. Give them identical control points along the common track.
    fork, merge = (900, -1080), (2540, -360)
    holz_base, holz = lift("Holzalm", "chair", rank="regular", label_at=0.49)
    holz_join, holz_fork = (1570, -130), (2070, -80)
    bypass = (2690, -520)
    piste(
        "Zillertal Shuttle",
        wedel,
        fork,
        (1300, -670),
        holz_join,
        holz_fork,
        merge,
        bypass,
        hochfuegen,
        label_at=2.4,
    )
    piste(
        "Holzalm",
        holz,
        holz_join,
        holz_fork,
        merge,
        (2820, -195),
        holz_base,
        rank="regular",
        label_at=4.1,
    )
    piste(
        "Holzalmabfahrt",
        holz,
        (1710, 175),
        (2140, 170),
        (2760, 275),
        holz_base,
        rank="regular",
        label_at=1.9,
    )
    piste("Obitraudi", fork, (1200, -1300), (1730, -1260), (2230, -850), merge, label_at=1.57)
    piste("Umfahrung Steilhang", holz_fork, (2500, 45), bypass, rank="regular", label_at=0.38)
    pfaffen = (3660, -1660)
    pfaffen_junction = (3900, -1930)
    piste("Pfaffenbühel", jet, pfaffen_junction, pfaffen, label_at=0.75)
    piste(
        "Pfaffenbühel zum 8er Jet", pfaffen, (3420, -1370), (3180, -1300), hochfuegen, label_at=2.05
    )
    lower_jet = (4070, -1140)
    piste("Pfaffenbühel II", pfaffen, (3830, -1300), lower_jet, rank="regular", label_at=1.35)
    race_base, race = lift("Pfaffenbühel III", "surface", rank="regular")
    piste("Pfaffenbühel III · RacePoint", race, (3420, -695), race_base, rank="regular")
    lamark_base, lamark = lift("Lamark I", "surface", rank="local")
    piste("Lamark · Anschluss Piste 13", lamark, (3340, -300), lamark_base, rank="regular")
    piste("Lamark", lamark, (3470, -105), lamark_base, rank="variant", label_at=1.2)

    # Waidoffen.
    waid_fork = (4450, -2650)
    waid_merge = (4580, -2090)
    piste("Waidoffen", summit, waid_fork, jet, waid_merge, waid, label_at=1.3)
    piste("Waidoffen Berg zu Tal", waid_fork, (4640, -2480), waid_merge, rank="variant")
    piste("Fun Line Hochfügen", summit, (4780, -2430), waid, rank="local")
    piste(
        "Pfaffenbühel nach Waidoffen",
        pfaffen_junction,
        (4260, -2020),
        waid,
        rank="regular",
        label_at=1.35,
    )
    piste(
        "8er Jet",
        waid,
        (4250, -1660),
        lower_jet,
        (3510, -510),
        (3190, -360),
        hochfuegen,
        label_at=2.7,
    )
    piste(
        "Waidoffen nach Pfaffenbühel II",
        waid,
        (4610, -1570),
        lower_jet,
        rank="regular",
        label_at=1.3,
    )

    # Keep connecting trails separate within each directory item.
    for feature in asset["runs"]:
        if feature["name"] != "Connecting pistes":
            continue
        if feature["sector"] == "Hochzillertal":
            guide(
                feature,
                "local",
                [panorama, oefeler],
                [central_fork, (-2540, -80)],
                [oefeler, hirsch_base],
            )
        else:
            guide(
                feature,
                "local",
                [hochfuegen, race_base],
                [race_base, holz_base],
                [(3510, -510), lamark],
                [holz_base, lamark_base],
            )

    lift("2er Öfelerbahn", "chair", traverse, oefeler, rank="local")
    lift("2er Pfaffenbühel", "chair", race_base, pfaffen_junction, rank="local")
    lift("Pfaffenbühel II", "surface", lower_jet, pfaffen, rank="local")
    for name in (
        "Marendalmlift I",
        "Marendalmlift II",
        "Parklift",
        "Zirbenlift I",
        "Telecorde I",
        "Telecorde II",
        "Telecorde III",
        "Achteralm",
        "Lamark III",
        "Lamark IV",
    ):
        lift(name, "surface", rank="local")
    for name in ("Lamark II", "Lamark IIIa", "Zirbenlift II"):
        lift(name, "surface", rank="twin")
    assert all(f.get("guide") for f in asset["runs"] + asset["lifts"])
