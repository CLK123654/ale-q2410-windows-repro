function [R,S] = rollout_cache_policy(C,policy,arrival,stateNames,pathStates,useGreedy)
staging = C.initial_staging_gib;
totalCost = 0;
totalOverflow = 0;
totalShortfall = 0;
rows = zeros(C.horizon_windows,7);
for window = 1:C.horizon_windows
    state = string(pathStates(window));
    ii = find(stateNames==state,1);
    storageGrid = C.staging_grid_gib(:);
    si = find(abs(storageGrid-staging)<=C.tie_tolerance,1);
    if isempty(si), error("路径存量不在合同格点中"); end
    available = staging+arrival(ii);
    if useGreedy
        dispatch = greedy_dispatch( ...
            staging,arrival(ii),C.delivery_target_gib(window));
    else
        dispatch = policy(window,si,ii);
    end
    raw = available-dispatch;
    overflowDrop = max(raw-C.capacity_gib,0);
    nextStaging = min(raw,C.capacity_gib);
    deliveryShortfall = max( ...
        C.delivery_target_gib(window)-dispatch,0);
    canaryDeficit = max(C.canary_minimum_gib-dispatch,0);
    backlogExcess = max(nextStaging- ...
        C.backlog_cap_next_staging_gib(window),0);
    stageCost = C.weights.delivery_shortfall*deliveryShortfall^2 + ...
        C.weights.canary_deficit*canaryDeficit^2 + ...
        C.weights.backlog_excess*backlogExcess^2 + ...
        C.weights.overflow_drop*overflowDrop^2;
    rows(window,:) = [window,staging,arrival(ii),dispatch, ...
        overflowDrop,nextStaging,stageCost];
    staging = nextStaging;
    totalCost = totalCost+stageCost;
    totalOverflow = totalOverflow+overflowDrop;
    totalShortfall = totalShortfall+deliveryShortfall;
end
terminalCost = C.weights.terminal_reserve * ...
    (staging-C.terminal_target_staging_gib)^2;
R = array2table(rows,'VariableNames', ...
    ["window","staging_before_gib","arrival_gib","dispatch_gib", ...
    "overflow_drop_gib","staging_after_gib","stage_cost"]);
    R.arrival_state = string(pathStates(:));
R = movevars(R,"arrival_state","After","window");
S = table(staging,totalOverflow,totalShortfall,terminalCost, ...
    totalCost+terminalCost,'VariableNames', ...
    ["final_staging_gib","total_overflow_drop_gib", ...
    "total_delivery_shortfall_gib","terminal_cost","total_cost"]);
end
