import CodeFacts
import Testing
@testable import Almena

private func labels(_ paths: [String]) -> [String] {
    let architecture = Architecture(paths: paths)
    return paths.map { architecture.place($0)?.label ?? "?" }
}
private func type(_ name: String, _ inherits: String...) -> FileFacts.Symbol {
    var symbol = FileFacts.Symbol(name: name, kind: .type, container: "", line: 1, end: 2)
    symbol.inherits = inherits
    return symbol
}

@Test func eachFileKnowsItsPart() {
    #expect(labels(["Cart/CartView.swift", "Cart/CartViewModel.swift", "Cart/Cart.swift", "Shared/Models/Price.swift", "Data/CartRepository.swift"]) ==
        ["V · MVVM", "VM · MVVM", "?", "M · MVVM", "Repository"])
    #expect(labels(["Pay/PayViewController.swift", "Pay/PayPresenter.swift", "Pay/PayInteractor.swift", "Pay/PayRouter.swift", "Pay/PayEntity.swift"]) ==
        ["V · VIPER", "P · VIPER", "I · VIPER", "R · VIPER", "E · VIPER"])
    #expect(labels(["A/AViewController.swift", "Models/User.swift"]) == ["C · MVC", "M · MVC"])
    #expect(labels(["A/AView.swift", "A/AViewModel.swift", "AppCoordinator.swift"]) == ["V · MVVM-C", "VM · MVVM-C", "C · MVVM-C"])
    #expect(labels(["AView.swift", "APresenter.swift", "BPresenter.swift"]) == ["V · MVP", "P · MVP", "P · MVP"])
    // Other languages have other customs.
    #expect(labels(["src/cart.view.ts", "src/cart-view-model.ts", "app/models/user.rb"]) == ["V · MVVM", "VM · MVVM", "M · MVVM"])
}

/// An old module and a new one can live together, and each one has its own.
@Test func eachModuleHasItsOwnPattern() {
    let paths = ["Old/PayView.swift", "Old/PayPresenter.swift", "Old/PayInteractor.swift", "Old/PayWireframe.swift", "New/CartView.swift", "New/CartViewModel.swift", "Shared/Models/User.swift"]
    #expect(labels(paths) == ["V · VIPER", "P · VIPER", "I · VIPER", "R · VIPER", "V · MVVM", "VM · MVVM", "Model"])
    let layers = Architecture(paths: paths).layers(["New/CartViewModel.swift", "New/CartView.swift", "Old/PayPresenter.swift", "Shared/Models/User.swift", "README.md"])
    #expect(layers.map(\.pattern) == [.mvvm, .viper, nil])
    #expect(layers[0].pieces.map(\.files.count) == [0, 1, 1] && layers[1].pieces.map(\.seat.letter) == ["V", "I", "P", "E", "R"])
}

/// A wrong answer is worse than none.
@Test func whatItDoesNotKnowItDoesNotSay() {
    #expect(labels(["Review.swift", "Preview.swift", "Interview.swift", "Remodel.swift", "Cart.swift", "notes.md", "View.png"]) == ["?", "?", "?", "?", "?", "?", "?"])
    // One presenter alone, or a view alone, is not a pattern.
    #expect(labels(["AView.swift", "SlidePresenter.swift"]) == ["View", "Presenter"])
    #expect(labels(["Tests/CartViewModelTests.swift", "CartView.swift"]) == ["Tests", "View"])
    #expect(Architecture.words("HTTPCartVM2") == ["http", "cart", "vm2"] && Architecture.words("cart_view-model") == ["cart", "view", "model"])
    #expect(labels(["CartViewModel+Prices.swift", "CartViewModelProtocol.swift", "CartView.swift"]) == ["VM · MVVM", "VM · MVVM", "V · MVVM"])
}

@Test func theTypeKnowsBetterThanItsFile() {
    let facts = [FileFacts(path: "Cart.swift", symbols: [type("CartScreen2", "View"), type("CartViewModel")]), FileFacts(path: "Home.swift", symbols: [type("Home", "View")]),
                 FileFacts(path: "Feature.swift", symbols: [type("Feature", "Reducer")])]
    let architecture = Architecture(paths: facts.map(\.path), facts: facts)
    #expect(architecture.place("Cart.swift") == nil)
    #expect(architecture.place("Cart.swift", type: "CartViewModel")?.part == .viewModel)
    #expect(architecture.place("Cart.swift", type: "CartScreen2")?.clue == .type("View"))
    #expect(architecture.place("Home.swift")?.clue == .type("View"))
    #expect(architecture.place("Feature.swift")?.label == "Reducer")
}

/// Every kind of software has its own pieces.
@Test func otherKindsOfSoftwareHaveTheirOwnPieces() {
    #expect(labels(["src/controllers/cart.controller.ts", "src/services/cart.service.ts", "src/repositories/cart.repository.ts", "src/models/cart.ts", "src/middleware/auth.ts"]) ==
        ["Controller", "Service", "Repository", "Model", "Middleware"])
    #expect(labels(["internal/api/handler.go", "internal/cart/service.go", "internal/cart/repository.go", "cmd/server/main.go", "db/migrations/001_cart.py"]) ==
        ["Handler", "Service", "Repository", "Command", "Migration"])
    let paths = ["src/controllers/cart.ts", "src/services/cart.ts", "src/repositories/cart.ts", "src/models/cart.ts", "src/routes/cart.ts"], architecture = Architecture(paths: paths)
    #expect(paths.map { architecture.place($0)?.seat?.part } == [.controller, .service, .repository, .model, .controller])
    #expect(paths.allSatisfy { architecture.place($0)?.pattern == .layered })
    #expect(Architecture(paths: ["shop/ports/bank.py", "shop/adapters/bank.py"]).place("shop/ports/bank.py")?.pattern == .hexagonal)
    #expect(labels(["app/controllers/carts_controller.rb", "app/models/cart.rb", "app/views/carts/show.html.erb", "app/jobs/clean.rb"]) == ["C · MVC", "M · MVC", "V · MVC", "Job"])
    #expect(labels(["src/pages/Cart.tsx", "src/components/Button.tsx", "src/hooks/useCart.ts", "src/lib/useCart.ts", "src/stores/cart.ts", "src/lib/cart.ts"]) == ["Page", "Component", "Hook", "Hook", "Store", "?"])
    #expect(labels(["shop/domain/cart.py", "shop/ports/payment_port.py", "shop/adapters/bank.py"]) == ["?", "Port", "Adapter"])
    #expect(labels(["shop/views.py", "shop/urls.py", "shop/models.py", "shop/serializers.py", "shop/tests/test_views.py"]) == ["Handler", "Routes", "Model", "Schema", "Tests"])
    #expect(labels(["dags/daily.py", "src/drivers/uart.c", "src/clients/bank.rs", "src/utils/dates.js"]) == ["Pipeline", "Driver", "Client", "Utils"])
}

@Test func theLayersOfACleanArchitectureAreItsFolders() {
    let paths = ["src/Shop.Domain/Entities/Cart.cs", "src/Shop.Application/Carts/AddItem.cs", "src/Shop.Infrastructure/Data/CartRepository.cs", "src/Shop.Web/Endpoints/Carts.cs", "tools/build.cs"]
    #expect(labels(paths) == ["Entity", "Application", "Repository", "Handler", "?"])
    let layers = Architecture(paths: paths).layers([paths[0], paths[2]])
    #expect(layers.map(\.pattern) == [.clean] && layers[0].pieces.map(\.files.count) == [0, 0, 1, 1])
    // Two of the folders are not enough.
    #expect(labels(["src/domain/cart.ts", "src/infrastructure/bank.ts"]) == ["?", "?"])
}

@Test func whatDrawsIsAPieceOfTheScreen() {
    var badge = FileFacts.Symbol(name: "Badge()", kind: .function, container: "", line: 1, end: 2)
    badge.view = true
    let facts = [FileFacts(path: "lib/badge.tsx", symbols: [badge]), FileFacts(path: "app/Badge.kt", symbols: [badge]), FileFacts(path: "shop/cart.py", symbols: [type("Cart", "Model")])]
    let architecture = Architecture(paths: facts.map(\.path), facts: facts)
    #expect(facts.map { architecture.place($0.path)?.part } == [.component, .view, .model])
}
