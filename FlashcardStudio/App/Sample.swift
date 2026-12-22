/// A small made-up deck that shows each kind of card.
let sampleNotes: [(path: String, text: String)] = [
    ("Sample/Space/Planets.md", """
    # Planets

    Which planet is the largest?
    ?
    **Jupiter**
    - More than twice as heavy as all the other planets together
    > [!tip] Remember
    > Jupiter was the king of the Roman gods.

    Which planet has the shortest year?
    ?
    - [ ] Venus
    - [x] Mercury
    - [ ] Mars
    - [ ] Earth
    Mercury is closest to the Sun and goes round it in 88 days.

    Which two planets have no moons?
    ?
    - [x] Mercury
    - [x] Venus
    - [ ] Mars
    - [ ] Neptune
    Mars has two small ones, Phobos and Deimos.

    How do the inner and outer planets differ?
    ?
    | Planets | Made of | Size |
    |---|---|---|
    | Inner four | Rock | Small |
    | Outer four | Gas and ice | Large |

    """),
    ("Sample/Trees/Leaves.md", """
    # Leaves

    What do leaves make from light, water and air?::Sugar, and oxygen as well

    Oak:::Quercus

    Leaves look green because of {{chlorophyll}}, which is held in the {{chloroplasts;;tiny parts of a cell}}.

    > [!question] Why do many trees drop their leaves in autumn?
    > To save water and energy while the ground is cold.

    """),
]
