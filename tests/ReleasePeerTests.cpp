#include "catapult/extensions/PeersConnectionTasks.h"
#include "catapult/cache_core/AccountStateCache.h"
#include "tests/test/cache/CacheTestUtils.h"
#include "tests/test/net/NodeTestUtils.h"
#include "tests/test/net/mocks/MockPacketWriters.h"
#include "tests/TestHarness.h"
#include <map>

namespace catapult { namespace extensions {
	namespace {
		class DelayedConnections final : public mocks::MockPacketWriters {
		public:
			void connect(const ionet::Node& node, const ConnectCallback& callback) override {
				ASSERT_TRUE(Pending.emplace(node.identity().Host, callback).second);
			}

			void finish(const ionet::Node& node, net::PeerConnectCode code) {
				auto handle = Pending.extract(node.identity().Host);
				ASSERT_FALSE(handle.empty());
				if (net::PeerConnectCode::Accepted == code)
					connectSync(node);
				handle.mapped()({code, node.identity(), nullptr});
			}

			std::map<std::string, ConnectCallback> Pending;
		};

		void CheckLateCompletion(net::PeerConnectCode lateCode) {
			auto cache = test::CreateEmptyCatapultCache();
			ionet::NodeContainer nodes(32, model::NodeIdentityEqualityStrategy::Host, ionet::BanSettings(),
					[]{ return Timestamp(1); }, [](auto){ return true; });
			auto key = Key();
			key[0] = 1;
			const auto roles = ionet::NodeRoles::Voting | ionet::NodeRoles::IPv4;
			const auto oldPeer = test::CreateNamedNode({ key, "192.0.2.1" }, "old", roles);
			const auto newPeer = test::CreateNamedNode({ key, "192.0.2.2" }, "new", roles);
			key[0] = 2;
			const auto stable = test::CreateNamedNode({ key, "192.0.2.3" }, "stable", roles);
			ASSERT_TRUE(nodes.modifier().add(oldPeer, ionet::NodeSource::Dynamic));
			ASSERT_TRUE(nodes.modifier().add(stable, ionet::NodeSource::Dynamic));

			DelayedConnections writers;
			auto serviceId = ionet::ServiceIdentifier(0x46494E4C);
			SelectorSettings settings(cache, Importance(100), nodes, serviceId, ionet::IpProtocol::IPv4,
					ionet::NodeRoles::Voting, { 5, 8, 250, 2 });
			settings.ImportanceRetriever = [](const auto&){ return ImportanceDescriptor{ Importance(1), Importance(100) }; };
			auto task = CreateConnectPeersTask(settings, writers);
			auto first = task.Callback();
			ASSERT_EQ(2u, writers.Pending.size());
			writers.finish(stable, net::PeerConnectCode::Accepted);
			ASSERT_TRUE(nodes.modifier().add(newPeer, ionet::NodeSource::Dynamic));
			writers.finish(oldPeer, lateCode);
			EXPECT_EQ(thread::TaskResult::Continue, first.get());
			{
				auto view = nodes.view();
				EXPECT_EQ(1u, view.getNodeInfo(stable.identity()).interactions(Timestamp(1)).NumSuccesses);
				const auto counters = view.getNodeInfo(newPeer.identity()).interactions(Timestamp(1));
				EXPECT_EQ(0u, counters.NumFailures);
				EXPECT_EQ(0u, counters.NumSuccesses);
			}

			// Simulate the old connections going away before the next round.
			DelayedConnections nextWriters;
			auto nextTask = CreateConnectPeersTask(settings, nextWriters);
			auto next = nextTask.Callback();
			ASSERT_EQ(2u, nextWriters.Pending.size());
			nextWriters.finish(newPeer, net::PeerConnectCode::Accepted);
			nextWriters.finish(stable, net::PeerConnectCode::Accepted);
			EXPECT_EQ(thread::TaskResult::Continue, next.get());
			EXPECT_EQ(1u, nodes.view().getNodeInfo(newPeer.identity()).interactions(Timestamp(1)).NumSuccesses);
		}
	}

	TEST(ReleasePeerTests, DiscardsLateSuccessAndRunsNextRound) {
		CheckLateCompletion(net::PeerConnectCode::Accepted);
	}

	TEST(ReleasePeerTests, DiscardsLateFailureAndRunsNextRound) {
		CheckLateCompletion(net::PeerConnectCode::Timed_Out);
	}
}}
