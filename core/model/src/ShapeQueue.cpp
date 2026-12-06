#include "xournal/model/ShapeQueue.h"

#include "ShapePolygon.h"

#include <algorithm>
#include <limits>

namespace xournal
{
    using namespace shapefit;

    namespace
    {
        using Chain = std::vector<Piece>; // one stroke's pieces in drawing order

        Chain Reversed(Chain const& chain)
        {
            Chain out;
            for (auto it = chain.rbegin(); it != chain.rend(); ++it) out.push_back(it->Reversed());
            return out;
        }

        /// The strokes' pieces in drawing order, each stroke forwards or reversed - whichever way makes the gaps
        /// between consecutive strokes (the last back to the first included) smallest in sum. Of equal sums the first
        /// in the order counts (bit i of the mask reverses stroke i: all forwards first).
        std::vector<Piece> Oriented(std::vector<Chain> const& chains)
        {
            size_t n = chains.size();
            size_t masks = size_t{ 1 } << n;
            double best = std::numeric_limits<double>::infinity();
            size_t bestMask = 0;
            for (size_t mask = 0; mask < masks; ++mask)
            {
                auto start = [&](size_t i) { return (mask >> i & 1) ? chains[i].back().to : chains[i].front().from; };
                auto end = [&](size_t i) { return (mask >> i & 1) ? chains[i].front().from : chains[i].back().to; };
                double gaps = 0;
                for (size_t i = 0; i < n; ++i) gaps += Distance(end(i), start((i + 1) % n));
                if (gaps < best) best = gaps, bestMask = mask;
            }
            std::vector<Piece> pieces;
            for (size_t i = 0; i < n; ++i)
            {
                Chain chain = (bestMask >> i & 1) ? Reversed(chains[i]) : chains[i];
                pieces.insert(pieces.end(), chain.begin(), chain.end());
            }
            return pieces;
        }
    }

    std::optional<JoinedShape> ShapeQueue::Recognize(std::vector<Point> const& stroke)
    {
        auto alone = RecognizeShape(stroke, rules);
        if (alone && alone->kind != RecognizedKind::Line) return JoinedShape{ std::move(*alone), {} };
        for (size_t k = std::min(lines.size(), static_cast<size_t>(std::max(0, rules.maxSides - 1))); k >= 1; --k)
        {
            if (auto shape = Join(stroke, k))
            {
                JoinedShape joined{ std::move(*shape), {} };
                for (size_t i = lines.size() - k; i < lines.size(); ++i) joined.joined.push_back(lines[i].id);
                return joined;
            }
        }
        if (alone) return JoinedShape{ std::move(*alone), {} };
        Reset();
        return std::nullopt;
    }

    std::optional<RecognizedShape> ShapeQueue::Join(std::vector<Point> const& stroke, size_t k) const
    {
        if (stroke.empty()) return std::nullopt;
        Point origin = stroke.front();
        std::vector<Point> p = LocalPoints(stroke, origin);
        if (p.size() < 3 || Extent(p) < rules.joinMinSize) return std::nullopt;
        Chain current = StrokePieces(p, rules);
        size_t total = k + current.size();
        if (current.empty() || total < 3 || total > static_cast<size_t>(rules.maxSides)) return std::nullopt;
        std::vector<Chain> chains;
        for (size_t i = lines.size() - k; i < lines.size(); ++i)
        {
            chains.push_back({ LinePiece(Minus(lines[i].from, origin), Minus(lines[i].to, origin)) });
        }
        chains.push_back(std::move(current));
        auto shape = PolygonShape(Oriented(chains), rules);
        if (shape)
        {
            for (auto& q : shape->points) q = Plus(q, origin);
        }
        return shape;
    }

    void ShapeQueue::Written(JoinedShape const& shape, StrokeId id)
    {
        if (shape.shape.kind != RecognizedKind::Line || !shape.joined.empty() || shape.shape.points.size() != 2)
        {
            Reset();
            return;
        }
        lines.push_back({ id, shape.shape.points[0], shape.shape.points[1] });
        size_t keep = static_cast<size_t>(std::max(0, rules.maxSides - 1));
        if (lines.size() > keep) lines.erase(lines.begin(), lines.end() - static_cast<std::ptrdiff_t>(keep));
    }

    std::vector<StrokeId> ShapeQueue::Queued() const
    {
        std::vector<StrokeId> ids;
        for (auto const& line : lines) ids.push_back(line.id);
        return ids;
    }
}
