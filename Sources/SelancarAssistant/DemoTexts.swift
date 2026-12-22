/// What the pretend AI writes.
extension DemoAssistant {
    static let plain = """
        A good first wave is **small, slow and predictable**.

        - **Height:** knee to waist high. Bigger waves are faster and harder to leave.
        - **Bottom:** sand, not reef. You will fall often in the first hours.
        - **Shape:** it breaks slowly from one side to the other, so there is time to stand up.
        - **Wind:** little wind, or wind from the land. Wind from the sea makes the surface choppy.

        Go two hours before or after low tide at first, and ask a local which part of the beach is safe. Many beaches have a \
        current that pulls out to sea, and it is easy to miss from the shore.
        """

    static let comparison = """
        For a first trip, pick **Kuta**. The other two are better later.

        | Place | Waves break over | Good for |
        |---|---|---|
        | **Kuta**, Bali | Sand | First lessons |
        | **Uluwatu**, Bali | Reef below cliffs | Experienced surfers |
        | **Mentawai Islands** | Reef, reached by boat | Confident surfers with time |

        Kuta has surf schools on the beach, so you can start without your own board.
        """

    static let formation = """
        Waves are made by **wind** pushing on the water. Three things decide how big they get:

        - **Speed:** how hard the wind blows.
        - **Time:** how long it keeps blowing.
        - **Fetch:** how far it blows over open water without a change of direction.

        Far from the storm the waves sort themselves into long, even lines, called swell. That is what surfers wait for.
        """

    static let weekend = """
        Three of the 40 places suit a beginner this weekend. The forecasts here are made up for this demo.

        | Place | Saturday | Sunday |
        |---|---|---|
        | **Kuta** | 0.8 m, light wind | 0.9 m, light wind |
        | **Batu Karas** | 0.9 m, calm | 1.0 m, calm |
        | **Senggigi** | 0.7 m, windy | 0.8 m, light wind |

        **Batu Karas on Saturday morning** looks best: the waves are slow and there is hardly any wind before 10.
        """

    static let spots = [
        "Kuta", "Legian", "Seminyak", "Canggu", "Medewi", "Balangan", "Padang Padang", "Uluwatu", "Nusa Dua", "Keramas",
        "Batu Karas", "Cimaja", "Pangandaran", "Pacitan", "Plengkung", "Senggigi", "Selong Belanak", "Gerupuk", "Ekas",
        "Lakey Peak",
        "Scar Reef", "Yo-Yo", "Nihiwatu", "Nemberala", "Boa", "Lagundri", "Asu", "Macaronis", "Lance’s Right", "Krui",
        "Mandiri", "Ujung Bocur", "Simeulue", "Lhoknga", "Tanjung Lesung", "Sawarna", "Bagus Laut", "Watu Karung", "Srau",
        "Red Island",
    ]

    /// Long, with a table and code, to see and to measure how a full answer arrives.
    static let guide: String = {
        var text = """
            # A first week of surfing in Bali

            This plan is for someone who can swim well and has never stood on a board. It uses **two short sessions a day**, \
            because tired arms are the main reason for bad falls. Read [how waves form](https://en.wikipedia.org/wiki/Wind_wave) \
            first if the words are new to you.

            ## What to bring

            - A **soft board**, 8 feet or longer. It floats well and hurts less.
            - A shirt against the sun and against rubbing on the board.
              - Reef shoes only where the bottom is rock.
            - Sunscreen with zinc, put on 20 minutes before the water.
            - Water. Two litres for a morning is not too much.


            """
        let days = [
            (
                "Sand and balance",
                "Stay where you can stand. Lie on the board, find the middle and paddle along the beach. Then turn around and let the white water push you in, ten or twenty times, without trying to stand."
            ),
            (
                "Standing up",
                "Practise the jump on the sand first: hands under the shoulders, one quick movement, knees soft. In the water, look at the beach and not at your feet. The board goes where you look."
            ),
            (
                "Reading the water",
                "Sit on the sand for a quarter of an hour before you go in. Find the place where fewer waves break. That is often the channel, and it is also where a current pulls out."
            ),
            (
                "A day of rest",
                "Your shoulders need it. Walk to a reef break and watch how better surfers wait, turn and let waves pass. It teaches more than another tired session."
            ),
            (
                "Green waves",
                "Go a little deeper with a teacher. Paddle earlier than feels right, and keep paddling two strokes after the wave lifts the board."
            ),
        ]
        for (index, day) in days.enumerated() {
            text +=
                "## Day \(index + 1): \(day.0)\n\n\(day.1)\n\n1. Warm up for *five minutes*.\n2. Surf for about an hour.\n3. Stop while it still feels good.\n\n"
        }
        text += """
            ## Tides for the week

            The numbers are made up for this demo. Look up the real ones before you go.

            | Day | Low | High | Best time |
            |:---|---:|---:|---|
            | Monday | 05:40, 0.4 m | 11:50, 2.1 m | 07:00 to 09:00 |
            | Tuesday | 06:20, 0.4 m | 12:30, 2.2 m | 07:30 to 09:30 |
            | Wednesday | 07:00, 0.5 m | 13:10, 2.2 m | 08:00 to 10:00 |
            | Thursday | 07:40, 0.6 m | 13:50, 2.1 m | Rest day |
            | Friday | 08:20, 0.7 m | 14:30, 2.0 m | 09:00 to 11:00 |

            If you like to work it out yourself, this is the rule of twelfths. It says how much the water has risen after each hour:

            ```python
            low, high = 0.4, 2.1
            parts = [1, 2, 3, 3, 2, 1]
            level = low
            for hour, part in enumerate(parts, start=1):
                level += (high - low) * part / 12
                print(f"after {hour} h: {level:.2f} m")
            ```

            > The water moves fastest in the third and fourth hour. That is when currents are strongest.

            ## Before every session

            Ask a lifeguard or a surf school where it is safe today. **Never paddle out alone**, and if a current takes you, do not \
            swim against it. Lie on the board, paddle to the side and come back where the waves break.
            """
        return text
    }()
}
