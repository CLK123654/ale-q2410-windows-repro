function [V,policy] = solve_cache_dispatch(C,P,arrival)
S = C.staging_grid_gib(:);
A = C.dispatch_grid_gib(:);
H = C.horizon_windows;
capacity = C.capacity_gib;
ns = numel(S);
ni = numel(arrival);
V = zeros(H+1,ns,ni);
policy = zeros(H,ns,ni);
terminalCost = C.weights.terminal_reserve * (S-C.terminal_target_staging_gib).^2;
for ii = 1:ni
    V(H+1,:,ii) = terminalCost';
end
for window = H:-1:1
    for si = 1:ns
        for ii = 1:ni
            bestValue = inf;
            bestDispatch = inf;
            for ai = 1:numel(A)
                dispatch = A(ai);
                available = S(si)+arrival(ii);
                if dispatch > available, continue; end
                raw = available-dispatch;
                overflow = max(raw-capacity,0);
                nextStaging = min(raw,capacity);
                nextIndex = find(abs(S-nextStaging)<=C.tie_tolerance,1);
                if isempty(nextIndex), error("下一窗口存量不在合同格点中"); end
                shortfall = max(C.delivery_target_gib(window)-dispatch,0);
                canary = max(C.canary_minimum_gib-dispatch,0);
                backlog = max(nextStaging-C.backlog_cap_next_staging_gib(window),0);
                stage = C.weights.delivery_shortfall*shortfall^2 + ...
                    C.weights.canary_deficit*canary^2 + ...
                    C.weights.backlog_excess*backlog^2 + ...
                    C.weights.overflow_drop*overflow^2;
                future = P(ii,:)*reshape(V(window+1,nextIndex,:),[],1);
                total = stage+future;
                if total < bestValue-C.tie_tolerance || ...
                        (abs(total-bestValue)<=C.tie_tolerance && dispatch<bestDispatch)
                    bestValue = total;
                    bestDispatch = dispatch;
                end
            end
            V(window,si,ii) = bestValue;
            policy(window,si,ii) = bestDispatch;
        end
    end
end
end
