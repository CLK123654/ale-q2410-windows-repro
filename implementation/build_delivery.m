function build_delivery(inputRoot,outputRoot)
requiredTop = ["README.md","cache_dispatch_contract.json", ...
    "arrival_state_transitions.csv","arrival_paths.csv","starter"];
entries = dir(inputRoot);
entries = entries(~ismember({entries.name},{'.','..'}));
assert(all(ismember(requiredTop,string({entries.name}))));
starterEntries = dir(fullfile(inputRoot,"starter"));
starterEntries = starterEntries(~ismember({starterEntries.name},{'.','..'}));
assert(isequal(string({starterEntries.name}),"greedy_dispatch.m"));
starterText = fileread(fullfile(inputRoot,"starter","greedy_dispatch.m"));
assert(startsWith(strtrim(starterText),"function dispatch = greedy_dispatch"));

C = jsondecode(fileread(fullfile(inputRoot,"cache_dispatch_contract.json")));
requiredContractFields = ["version","horizon_windows","capacity_gib", ...
    "staging_grid_gib","dispatch_grid_gib","arrival_states", ...
    "delivery_target_gib","canary_minimum_gib", ...
    "backlog_cap_next_staging_gib","weights", ...
    "terminal_target_staging_gib","initial_staging_gib", ...
    "initial_arrival_state","tie_break","tie_tolerance", ...
    "bellman_residual_tolerance"];
assert(all(ismember(requiredContractFields,string(fieldnames(C))')));
assert(C.horizon_windows>0 && C.capacity_gib>0);
assert(numel(C.delivery_target_gib)==C.horizon_windows);
assert(numel(C.backlog_cap_next_staging_gib)==C.horizon_windows);
assert(issorted(C.staging_grid_gib) && ismember(0,C.staging_grid_gib));
assert(issorted(C.dispatch_grid_gib) && ismember(0,C.dispatch_grid_gib));
assert(string(C.tie_break)=="lowest_dispatch_gib");
assert(C.tie_tolerance>=0 && C.bellman_residual_tolerance>=0);
arrivalContractIds = string({C.arrival_states.id});
arrivalContractValues = [C.arrival_states.arrival_gib];
assert(numel(unique(arrivalContractIds))==numel(arrivalContractIds));
T = readtable(fullfile(inputRoot,"arrival_state_transitions.csv"), ...
    'TextType','string');
assert(isequal(string(T.Properties.VariableNames), ...
    ["from_state","p_Q","p_N","p_B","arrival_gib"]));
assert(isequal(T.from_state,arrivalContractIds'));
P = [T.p_Q,T.p_N,T.p_B];
arrival = T.arrival_gib;
assert(all(P>=0,"all") && max(abs(sum(P,2)-1))<=1e-12);
stateNames = T.from_state;
Q = readtable(fullfile(inputRoot,"arrival_paths.csv"), ...
    'TextType','string');
assert(isequal(string(Q.Properties.VariableNames), ...
    ["path_id","window1","window2","window3","window4","window5","window6"]));
assert(height(Q)>=1 && numel(unique(Q.path_id))==height(Q));
pathStates = Q{:,2:7};
assert(all(ismember(pathStates,["Q","N","B"]),"all"));

addpath(fullfile(inputRoot,"starter"));
starterPathCleanup = onCleanup(@() rmpath(fullfile(inputRoot,"starter"))); %#ok<NASGU>

[V,policy] = solve_cache_dispatch(C,P,arrival);
storageGrid = C.staging_grid_gib(:);
valueCount = (C.horizon_windows+1)*numel(storageGrid)*numel(arrival);
policyCount = C.horizon_windows*numel(storageGrid)*numel(arrival);
valueLayer = zeros(valueCount,1);
valueWindow = strings(valueCount,1);
valueStaging = zeros(valueCount,1);
valueState = strings(valueCount,1);
valueCost = zeros(valueCount,1);
policyWindow = zeros(policyCount,1);
policyStaging = zeros(policyCount,1);
policyState = strings(policyCount,1);
policyDispatch = zeros(policyCount,1);
policyNext = zeros(policyCount,1);
policyOverflow = zeros(policyCount,1);
policyValue = zeros(policyCount,1);
valueIndex = 0;
policyIndex = 0;
for layer = 1:C.horizon_windows+1
    for si = 1:numel(storageGrid)
        for ii = 1:numel(arrival)
            valueIndex = valueIndex+1;
            valueLayer(valueIndex) = layer;
            if layer <= C.horizon_windows
                valueWindow(valueIndex) = string(layer);
            else
                valueWindow(valueIndex) = "terminal";
            end
            valueStaging(valueIndex) = storageGrid(si);
            valueState(valueIndex) = stateNames(ii);
            valueCost(valueIndex) = V(layer,si,ii);
            if layer <= C.horizon_windows
                policyIndex = policyIndex+1;
                dispatch = policy(layer,si,ii);
                available = storageGrid(si)+arrival(ii);
                raw = available-dispatch;
                overflowDrop = max(raw-C.capacity_gib,0);
                nextStaging = min(raw,C.capacity_gib);
                nextIndex = find(abs(storageGrid-nextStaging)<=C.tie_tolerance,1);
                assert(~isempty(nextIndex));
                policyWindow(policyIndex) = layer;
                policyStaging(policyIndex) = storageGrid(si);
                policyState(policyIndex) = stateNames(ii);
                policyDispatch(policyIndex) = dispatch;
                policyNext(policyIndex) = nextStaging;
                policyOverflow(policyIndex) = overflowDrop;
                policyValue(policyIndex) = V(layer,si,ii);
            end
        end
    end
end
valueTable = table(valueLayer,valueWindow,valueStaging,valueState,valueCost, ...
    'VariableNames',["layer","window","staging_gib","arrival_state","value"]);
policyTable = table(policyWindow,policyStaging,policyState,policyDispatch, ...
    policyNext,policyOverflow,policyValue,'VariableNames', ...
    ["window","staging_gib","arrival_state","dispatch_gib", ...
    "next_staging_gib","overflow_drop_gib","value"]);
rolloutParts = cell(height(Q),1);
summaryParts = cell(height(Q),1);
pathId = strings(height(Q),1);
optimizedTotalCost = zeros(height(Q),1);
greedyTotalCost = zeros(height(Q),1);
greedySummaryParts = cell(height(Q),1);
for k = 1:height(Q)
    sequence = Q{k,2:7};
    [R,S] = rollout_cache_policy(C,policy,arrival,stateNames,sequence,false);
    [~,G] = rollout_cache_policy(C,policy,arrival,stateNames,sequence,true);
    R.path_id = repmat(Q.path_id(k),height(R),1);
    R = movevars(R,"path_id","Before","window");
    S.path_id = Q.path_id(k);
    S = movevars(S,"path_id","Before","final_staging_gib");
    rolloutParts{k} = R;
    summaryParts{k} = S;
    G.path_id = Q.path_id(k);
    G = movevars(G,"path_id","Before","final_staging_gib");
    greedySummaryParts{k} = G;
    pathId(k) = Q.path_id(k);
    optimizedTotalCost(k) = S.total_cost;
    greedyTotalCost(k) = G.total_cost;
end
allRollout = vertcat(rolloutParts{:});
allSummary = vertcat(summaryParts{:});
allGreedySummary = vertcat(greedySummaryParts{:});
costReduction = greedyTotalCost-optimizedTotalCost;
preferredPlan = repmat("dynamic_programming",height(Q),1);
preferredPlan(costReduction<0) = "greedy";
preferredPlan(abs(costReduction)<=C.tie_tolerance) = "equal";
baselineTable = table(pathId,optimizedTotalCost,greedyTotalCost, ...
    costReduction,preferredPlan,'VariableNames',["path_id","optimal_cost", ...
    "greedy_cost","cost_difference","preferred_plan"]);

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end
resultsRoot = fullfile(outputRoot,"results");
stagingResults = fullfile(outputRoot,"results.staging");
if isfolder(stagingResults)
    rmdir(stagingResults,"s");
end
mkdir(stagingResults);
stagingCleanup = onCleanup(@() removeStaging(stagingResults)); %#ok<NASGU>
writetable(valueTable,fullfile(stagingResults,"value_function.csv"));
writetable(policyTable,fullfile(stagingResults,"dispatch_policy.csv"));
writetable(allRollout,fullfile(stagingResults,"path_schedule.csv"));
writetable(allSummary,fullfile(stagingResults,"path_summary.csv"));
writetable(allGreedySummary,fullfile(stagingResults,"greedy_path_summary.csv"));
writetable(baselineTable,fullfile(stagingResults,"baseline_comparison.csv"));
bestCount = sum(baselineTable.preferred_plan=="dynamic_programming");
equalCount = sum(baselineTable.preferred_plan=="equal");
meanDifference = mean(baselineTable.cost_difference);
lines = ["#CDN缓存预热窗口排程";""; ...
    "全状态策略由六窗口有限时域动态规划生成，值函数与动作保存在results目录。"; ...
    "历史路径逐窗排程保存在path_schedule.csv，path_summary.csv记录总成本与末态储备。";""; ...
    "动态规划成本更低的路径数："+bestCount; ...
    "两种方案成本相同的路径数："+equalCount; ...
    "贪心方案相对动态规划的平均成本差："+sprintf("%.6f",meanDifference);""; ...
    "发布负责人先结合全状态策略和历史路径对照确认预热安排，维护窗值班负责现场流量切换与条件回滚。"];
if isfolder(resultsRoot)
    rmdir(resultsRoot,"s");
end
assert(movefile(stagingResults,resultsRoot));
fid = fopen(fullfile(outputRoot,"DISPATCH_PLAN.md"),"w");
assert(fid>=0);fprintf(fid,"%s\n",lines);fclose(fid);
end

function removeStaging(path)
if isfolder(path)
    rmdir(path,"s");
end
end
