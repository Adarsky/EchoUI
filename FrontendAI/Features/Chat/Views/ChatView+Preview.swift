import SwiftUI
import SwiftData

// MARK: - Preview
#Preview {
    let previewMessages: [ChatMessageModel] = [
        ChatMessageModel(content: "Hey, can you help me plan my week?", isUser: true),
        ChatMessageModel(content: "Absolutely. What are your top 3 priorities this week?", isUser: false),
        ChatMessageModel(content: "Ship onboarding UI, clean up tech debt, and prepare demo notes.", isUser: true),
        ChatMessageModel(content: "Great set. Want a day-by-day schedule or a priority matrix first?", isUser: false),
        ChatMessageModel(content: "Day-by-day please.", isUser: true),
        ChatMessageModel(content: "Monday: scope + blockers. Tuesday: core UI. Wednesday: polish and tests.", isUser: false),
        ChatMessageModel(content: "Continue.", isUser: true),
        ChatMessageModel(content: "Thursday: bugfix and edge cases. Friday: demo run-through and release prep.", isUser: false),
        ChatMessageModel(content: "Can you add buffer time?", isUser: true),
        ChatMessageModel(content: "Yes. Add two 45-minute buffers on Tue and Thu for unexpected issues.", isUser: false),
        ChatMessageModel(content: "Also remind me to write release notes.", isUser: true),
        ChatMessageModel(content: "Added: Friday 10:00 AM release notes draft, 2:00 PM final pass.", isUser: false),
        ChatMessageModel(content: "What should I cut if I slip a day?", isUser: true),
        ChatMessageModel(content: "Cut non-critical animations first, then defer low-risk refactors.Cut non-critical animations first, then defer low-risk refactors.Cut non-critical animations first, then defer low-risk refactors.\n Cut non-critical animations first, then defer low-risk refactors.", isUser: false),
        ChatMessageModel(content: "Give me a quick standup format.", isUser: true),
        ChatMessageModel(content: "Yesterday, Today, Blockers, Risks. Keep each section to one sentence.", isUser: false),
        ChatMessageModel(content: "Nice. Can you summarize all this in 5 bullets?", isUser: true),
        ChatMessageModel(content: "1) Focus on onboarding UI.\n2) Timebox tech debt.\n3) Add buffer slots.\n4) Prepare demo early.\n5) Ship with clear release notes.", isUser: false),
        ChatMessageModel(content: "Looks good. Add a motivational line.", isUser: true),
        ChatMessageModel(content: "Progress beats perfection. Ship small, improve fast.", isUser: false),
        ChatMessageModel(content: "Thanks!", isUser: true),
        ChatMessageModel(content: "Anytime. I can also generate a checklist if you want.", isUser: false)
    ]

    chatViewPreview(messages: previewMessages)
}

#Preview("The Cartographer's Last Map") {
    let story = """
        # The Cartographer's Last Map

        ## Chapter One: The Tide That Remembered

        Elias Thorn had spent forty years drawing coastlines that refused to stay still. He sat now in the cramped cabin of the *Gull's Patience*, a ship that creaked like an old man's knees, and stared at a parchment covered in **impossible lines**. The ink was fresh, yet the shapes shifted when he blinked—*not from the lantern's flicker, but from something deeper, something the sea itself was trying to tell him*.

        His fingers, stained blue from a hundred ports, traced the edge of a landmass that no atlas had ever named. *A tear slipped down his cheek, not of sorrow, but of exhaustion*. He had chased this phantom for three years, ever since the storm that took his daughter.

        > "You're chasing ghosts, Elias," the harbor master had warned. "The ocean doesn't give back what it swallows."

        But Elias knew better. The map wasn't a ghost. It was a **memory**.

        ## The Storm's Echo

        Three years earlier, the *Evening Star*—his own vessel, crewed by his daughter Mara and twelve loyal sailors—had vanished in a squall off the **Sargasso of the South**. No wreckage. No bodies. Only a single bottle washed ashore weeks later, containing a scrap of parchment with a single word: *Neridia*.

        No one had heard of Neridia. It wasn't in any chart. But Elias, a cartographer by trade and a father by grief, began to notice patterns. *He spent sleepless nights cross-referencing tide tables, old sailors' yarns, and the mad scribbles of forgotten explorers*. Slowly, a shape emerged: an island that appeared only when the moon was new and the water temperature dropped below a certain threshold. An island that *moved*.

        Now, with the *Gull's Patience* anchored at the exact coordinates he had calculated, the impossible map began to glow faintly under the candlelight. **The ink was not ink at all—it was bioluminescent algae, harvested from the bellies of deep-sea fish, reacting to the presence of something ancient**.

        *He blew out the lantern and waited*.

        ## The Island Rises

        At midnight, the sea went silent. No wind. No waves. The stars above blinked out one by one, as if a great hand were covering them. Then, from the black water, *a sound like a thousand whispered apologies*.

        The *Gull's Patience* lurched. Elias stumbled onto the deck, clutching the map. Before him, rising from the depths like a breaching whale, came **Neridia**.

        It was not an island of rock and soil. It was a *living reef*, a floating mass of coral and kelp and bioluminescent tendrils, massive enough to swallow a fleet. At its center stood a spire of obsidian, and around it—*Elias's heart seized*—the rotting hull of the *Evening Star*.

        *He screamed his daughter's name into the wind*.

        No answer. But the tendrils on the island's edge began to weave together, forming a bridge of woven seaweed and bone. *The map in his hand grew warm, then hot, then scalding*. He dropped it, and it did not fall—it floated, then drifted toward the bridge, as if leading the way.

        ## The Keeper of the Reef

        Elias crossed the bridge with a lantern in one hand and a rusted cutlass in the other. The surface of Neridia was soft underfoot, like walking on a sleeping giant's skin. Every step made the coral pulse with light, revealing carvings—**ancient symbols, not unlike the ones on the map**.

        At the base of the obsidian spire, he found a door. It opened without touch. Inside, the air smelled of salt and old blood. And there, sitting cross-legged on a throne of fused shells, was a figure.

        *She looked like his daughter*. But her eyes were milky white, and her hair had turned to strings of kelp. Gills opened and closed along her neck. When she spoke, her voice was the sound of waves grinding stones.

        "Father. You found the island that forgets."

        Elias fell to his knees. *The cutlass clattered away*. "Mara... what have you done?"

        She smiled, and it was the saddest smile he had ever seen. "I made a bargain. To save the crew. The island was hungry—it feeds on memories. I offered mine. All of them. In exchange, it let them go."

        *Elias's hands trembled*. "Then why are you still here?"

        "Because the island doesn't just take. It keeps. I am the Keeper now. The one who decides which memories are worth preserving and which are allowed to fade." She gestured to the walls, and for the first time Elias noticed **thousands of tiny glass orbs**, each containing a flickering image: a child's first step, a wedding kiss, a final goodbye. "The sea is full of drowning thoughts. I collect them."

        ## The Price of Return

        Elias listened, heartbroken. He wanted to take her home. But she was no longer wholly human. *She was part of the island, and the island was part of her*.

        "There is a way," she whispered. "But it requires a memory of equal weight. You have one. The memory of this moment—of finding me, of knowing the truth. Give it to the island, and I can walk free. But you will forget me. You will wake on your ship with an empty map and a healed heart, and you will live the rest of your days not knowing why the sea sometimes feels like a daughter's embrace."

        Elias looked at the map in his hand. The glowing lines were fading. *The island was preparing to sink again*.

        He thought of his empty house, his silent workshop, the bed he hadn't slept in for three years. He thought of the smell of Mara's hair when she was a child. And then he thought of the word she had sent in the bottle: *Neridia*.

        **Not a place. A promise.**

        *He reached out and touched her cold, webbed hand*. "I have a better memory to give," he said. "The memory of my grief."

        ## The New Map

        Mara's eyes widened. *The island trembled*. The obsidian spire cracked, and light poured from the fissures. The glass orbs began to vibrate, their images blurring into a swirl of color.

        Elias closed his eyes and remembered the storm. The screams. The cold water. The endless, hollow nights afterward. He gathered every ounce\u{20}
        """
    chatViewPreview(messages: [ChatMessageModel(content: story, isUser: false)])
}

@MainActor
private func chatViewPreview(messages: [ChatMessageModel]) -> some View {
    let bot = Bot(
        id: UUID(),
        name: "PreviewBot",
        avatarSystemName: "brain.head.profile",
        iconColor: .blue,
        subtitle: "Helpful assistant",
        date: "24.09.2020",
        isPinned: false,
        greeting: "Hello, how can I help you today?",
        avatarData: UIImage(resource: .appIconPreview).pngData()
    )
    return NavigationStack {
        ChatView(bot: bot, previewMessages: messages)
    }
    .modelContainer(chatViewPreviewModelContainer)
    .environmentObject(APIManager())
    .environment(PersonaManager())
}

private let chatViewPreviewModelContainer: ModelContainer = {
    let schema = Schema([
        BotModel.self,
        APIServer.self,
        ChatHistory.self,
        ChatFolder.self,
        ChatMessageEntity.self,
        PersonaModel.self
    ])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return try! ModelContainer(for: schema, configurations: [configuration])
}()
